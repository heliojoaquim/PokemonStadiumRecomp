## QA REPORT — Re-auditoria N-01 + item menor (commit 2f26713)

### 1. Identificação
- Tarefa: re-auditoria do bloqueante N-01 e do item menor (log "[sched] waiter delivered") do relatório lote 6.M (4ac116a).
- Componente: `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (submódulo), commit `2f26713` sobre `4ac116a`.
- Escopo: somente N-01, item menor, mensagem de commit e regressões diretamente ligadas. Build/eboot/`__cxa_guard` já verificados pelo CTO (não repetidos).
- Data da auditoria: 2026-11-30.

### 2. Resumo executivo
N-01 está corrigido na análise de código: o `return` de fim de corpo agora libera o baton via CAS no próprio ponteiro antes de sair, e o fluxo pós-retorno (`exited++` → `cleanup_thread`) é completo. O log `waiter delivered` agora é alcançável. A mensagem do commit foi corrigida. Não encontrei regressão de execução dupla.

Ressalva: a verificação foi estática (diff + leitura de `threads.cpp`, `scheduler_tick.cpp`, `mesgqueue.cpp`). **Nenhum teste comportamental foi executado.** O teste de aceitação do N-01 ("último corpo termina com demais parked → processo não congela") depende de execução no PS4 e continua pendente.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (diff 4ac116a→2f26713; L100–160 baton; L190–225 pump; L501–629 run_next_thread; L650–739 run_game_thread; L915–917 cleanup_thread)
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (L59, L120–141: cadência e chamada do pump)
- `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (L84–86, L303–310, L695–696: `g_vi_wakes`, `g_last_wake_mq`)

### 4. Testes executados

| ID | Teste | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-N01a | Retornos antecipados do waiter | Todo caminho de saída sem baton liberado deve ser tratado | Leitura de `run_next_thread` 501–629: listar `return`, `throw`, `break` | **APROVADO** (único `return` é L537, com release na L536). Demais saídas são `throw` (L520, L572, L604) | threads.cpp:520, 535–537, 572, 604 |
| T-N01b | CAS do dono | Release nunca apaga claim de terceiro | Leitura de `baton_release_owned_by` (L125–132) e `baton_self` (L117–120) | **APROVADO**: CAS `expected=self → 0`; se o owner foi sobrescrito (VIOLATION), o CAS falha sem efeito | threads.cpp:117–136 |
| T-N01c | Fluxo pós-retorno | `exited++` e `cleanup_thread` executam | Leitura de `run_game_thread` 709–738 | **APROVADO**: `context=nullptr` (L710) → `run_next_thread` retorna normalmente → `exited++` (L735) → `cleanup_thread(ctx)` (L738) | threads.cpp:709–738, 915–917 |
| T-N01d | Pump com baton livre | Após o release, o monitor volta a entregar; sem freeze | Leitura do pump (190–225) e do tick (120–141) | **APROVADO por análise**: pump a cada 50 ms, CAS `0→token` (L192), pula thread com `context==nullptr` (L209). Execução real **não feita** | scheduler_tick.cpp:59,120,130; threads.cpp:192,209,218 |
| T-N01e | Item menor: alcançabilidade do log | `waiter delivered` deve ser emitido | `do_send` incrementa `g_vi_wakes` (mesgqueue L695) dentro do wait; log agora está antes do `break` (threads.cpp:560–565 vs 566–567) | **APROVADO por análise**. Log emitido quando `woke && empty_wait_trace_due()`, antes do `break` | mesgqueue.cpp:695–696; threads.cpp:560–567 |
| T-MSG | Mensagem de commit | Afirmação "monitor pump is the backstop" corrigida | `git log -1 2f26713` no submódulo | **APROVADO**: a mensagem agora diz que a afirmação anterior era "FALSE as written" e que o pump só vira backstop com este release | commit 2f26713 |
| T-REG | Execução dupla após release | Thread morrendo não pode ser retomada nem executar guest | Análise de filas e de `context` | **APROVADO**: a thread estava em execução (fora de `running_queue`); `context` já é nullptr; após L536 só executa código C++ do host (`exited++`, enqueue no cleaner); não há segundo release no caminho | threads.cpp:536, 709–738; threads.cpp:209 |
| T-EXEC | Teste comportamental no PS4 ("fim de corpo com todos parked não congela") | Aceitação do N-01 | **NÃO EXECUTADO** (sem execução de console nesta re-auditoria) | **PENDENTE** | — |

### 5. Problemas encontrados

**Q-01 — LOW — Retenção do baton em saídas por `throw` no waiter (residual, não coberto pelo N-01)**
- Arquivo/linhas: `threads.cpp:571–573` (`osDestroyThread(NULLPTR)` dentro do loop), capturado em `threads.cpp:720` (`catch thread_terminated`) sem release.
- Descrição: se o contexto for zerado por terceiro enquanto o waiter segura o baton, o `throw` sai sem `baton_release()`. Isso reproduz a mesma classe de freeze do N-01.
- Reprodução: exige que outra thread destrua esta enquanto ela segura o baton. Pelo invariante do baton, só poderia ocorrer com destruição feita pelo host, fora do baton. Não reproduzido.
- Esperado: release antes de qualquer saída. Observado: sem release.
- Severidade: LOW (caminho improvável sob o invariante; não bloqueia).

**Q-02 — LOW — Ociosidade silenciosa após o último corpo (diagnosticabilidade)**
- Arquivo/linhas: `threads.cpp:535–537` (return antes do log `all guests parked` em L539–544 e antes do watchdog L599–605).
- Descrição: no caminho do N-01 não há linha de trace, e o watchdog de ociosidade não se aplica. Se nenhum evento do host chegar, o sistema fica ocioso sem log. Isso é o modelo pretendido ("idle aguardando host events"), mas um travamento real de jogo ficaria invisível no trace.
- Reprodução: encerrar o último corpo com todos parked e sem eventos do host.
- Esperado: pelo menos uma linha de trace indicando o estado ocioso. Observado: nenhuma.
- Severidade: LOW.

**Q-03 — INFO — Rastreabilidade do submódulo**
- Descrição: `git ls-tree HEAD lib/N64ModernRuntime` no repositório pai não retorna entrada, ou seja, o pai não registra o gitlink. O commit só é fixado pelo checkout do submódulo (HEAD do submódulo = `2f2671329d12dbabfe6ddfd06f50abc75cbb7525`, `threads.cpp` sem modificações locais). O git do pai também recusa o repositório por "dubious ownership" (usei `safe.directory='*'` apenas para leitura).
- Severidade: INFO. Recomendar registrar o gitlink ou documentar o pin.

### 6. Riscos identificados
- Risco residual de freeze silencioso pelo caminho de throw (Q-01), baixa probabilidade.
- Perda de visibilidade em ociosidade real (Q-02): um problema real pode parecer "aguardando host".
- Risco de aceitação: o N-01 está fechado por análise de código, não por execução. Se o teste comportamental falhar, a análise precisa ser revista.

### 7. Recomendações
Ao DEV:
1. (Q-02) Emitir uma linha de trace antes do `return` de L535–537 (por exemplo, `[sched] end-of-body idle: released baton, parked=...`), rate-limited se necessário.
2. (Q-01) Avaliar `baton_release()` antes de `osDestroyThread` em L571–573, ou documentar por que esse caminho é inalcançável sob o invariante.
3. (Q-03) Registrar o gitlink de `lib/N64ModernRuntime` no pai ou documentar o pin.

Ao CTO:
4. Executar, no install, o teste de aceitação: último corpo termina com demais parked e sem post do host → o processo não congela, e o pump volta a claimar o baton (`[vi] monitor pump…` aparecendo no trace). Só então considerar N-01 fechado.
5. Q-01 e Q-02 não bloqueiam a instalação.

### 8. Status final

**PASS WITH WARNINGS**

Justificativa: a análise estática confirma N-01, o item menor, a mensagem de commit e a ausência de execução dupla. Não é PASS pleno porque o teste comportamental obrigatório de N-01 não foi executado. Não é FAIL, porque não há falha de código confirmada no escopo.

**Recomendação: SEGUIR para install + run**, com o teste de aceitação do item 4 como critério de fechamento de N-01. Os itens Q-01 a Q-03 podem ir para uma rodada seguinte.
