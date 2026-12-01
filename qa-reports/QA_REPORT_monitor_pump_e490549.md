## QA REPORT

### 1. Identificação
- Tarefa: Auditoria focada do "monitor pump" (entrega de VI quando todas as guest threads estão estacionadas)
- Componente: `lib/N64ModernRuntime` (submódulo) — `ultramodern/src/threads.cpp`, `ultramodern/src/scheduler_tick.cpp`; referências `ultramodern/src/mesgqueue.cpp`, `ultramodern/src/scheduling.cpp`, `ultramodern/src/threadqueue.cpp`, `ultramodern/src/ultrainit.cpp`
- Escopo: commit `e490549` (runtime) sobre `563baf8`, 7 itens definidos pelo CTO. Build NÃO repetido (conforme solicitado). Sem execução no console. Sem alteração de código de produção.
- Data da auditoria: 2026-11-30 (commit do DEV às 03:00 -0300)

### 2. Resumo executivo
A auditoria foi feita por inspeção estática do diff e do código circundante, e por análise do único log de run #10 disponível (`logs/console/trace10/gate_log_20261130_024800.txt`). Não foram executados testes de runtime.

Resultado geral: **o pump não corrige a falha que motivou a mudança**. O log de run #10 mostra que o estado "todas as threads estacionadas com processo vivo" não ocorre: o último park dispara `THROW NoRunnable` de forma **síncrona** em `run_next_thread` (threads.cpp:449), que escapa para o `std::thread` e termina o processo com SIGABRT (log linhas 209, 243, 245). Os `~vi_retrace` que o DEV interpretou como "ticking com ninguém acordado" são, no log, as linhas do ring dump gerados pelo handler de crash, enquanto o processo ainda está vivo para escrevê-lo. O monitor (50 ms) nunca tem chance de agir: o throw ocorre no próprio park, e `run_next_thread` não consulta `external_messages` antes de lançar.

Além disso, o protocolo do baton tem uma brecha real: o caminho de wake do pump usa um store cego para liberar o baton (via `resume_thread`), contrariando a garantia "release é CAS, nunca store cego" escrita no commit. Isso permite que dois convidados executem simultaneamente em uma janela de microssegundos.

Pontos que estão corretos: o loop de drain termina, `wait_for_external_message_timed(…, 0)` é não bloqueante, o pump roda antes dos early-outs, e o caminho é `__ORBIS__`-only (desktop intocado).

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (linhas 40–156, 184–275)
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (linhas 60–189 baton e pump; 370–480 wait_for_resumed/resume_thread/run_next_thread; 481–660 run_game_thread/osStartThread/osCreateThread/osDestroyThread)
- `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (linhas 300–560 external queue, drain, wait_for_external_message[_timed]; 547–712 do_send/do_recv/osSendMesg)
- `lib/N64ModernRuntime/ultramodern/src/scheduling.cpp` (1–31 schedule_running_thread, swap_to_thread)
- `lib/N64ModernRuntime/ultramodern/src/threadqueue.cpp` (346–452 insert/pop/remove/empty, valid_thread_ptr)
- `lib/N64ModernRuntime/ultramodern/src/ultrainit.cpp` (20–45 preinit)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ultra64.h` (macros TO_PTR, RDRAM_ARG1, NULLPTR por plataforma)
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/blockingconcurrentqueue.h` e `lightweightsemaphore.h` (semântica de `wait_dequeue_timed` com timeout 0)
- `lib/N64ModernRuntime` `git show e490549` (diff completo, 2 arquivos, +97/−1)
- `logs/console/trace10/gate_log_20261130_024800.txt` (log de run #10, linhas 190–278)
- `qa-reports/QA_REPORT_lote6L.md` (contexto de auditorias anteriores sobre NoRunnable/parked_recv)

### 4. Testes executados

Nenhum teste de runtime foi executado (fora do escopo, e o CTO já verificou o build). Os testes abaixo são de inspeção e análise de log.

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Protocolo do baton — claim do monitor | Garantir que o claim não pisa em dono vivo | Leitura de `ultramodern_monitor_pump` (threads.cpp:151–156) e `baton_claim` (100–121) | **APROVADO** para o claim inicial (CAS 0→token, falha = skip) | threads.cpp:153 |
| T-02 | Protocolo do baton — release do monitor | Garantir que o release nunca apaga dono vivo | Leitura de threads.cpp:162–179 e de `resume_thread` (407–417) / `baton_release` (96–98) | **REPROVADO**: caminho de wake (threads.cpp:169→414) faz store cego para 0 | threads.cpp:96–98, 414 |
| T-03 | Janela de handoff com `swap_to_thread` | Verificar se o pump pode retomar o thread que está liberando o baton | Leitura de scheduling.cpp:17–31 | **REPROVADO**: o thread liberador é inserido em `running_queue` ANTES de `resume_thread_and_wait`, portanto visível ao pump na janela owner==0 | scheduling.cpp:23, 30 |
| T-04 | Terminação do loop de drain | Verificar se o `while` pode não terminar | Análise: o corpo só faz `pop` (threadqueue.cpp:390–400) e nunca `insert` | **APROVADO** (cada iteração encolhe a fila) | threads.cpp:162–174 |
| T-05 | Entrada inválida no loop (cabeça corrompida) | Verificar desreferência de `NULLPTR` retornado por pop | Análise: `thread_queue_pop` retorna `NULLPTR` quando `valid_thread_ptr` falha (threadqueue.cpp:394–397); `TO_PTR(OSThread, 0)` em ORBIS = `&rdram[0x80000000]` (ultra64.h:42) fora do buffer; o pump lê `t->context` sem checar `next != NULLPTR` | **REPROVADO** (defensivo): leitura fora do buffer no thread do monitor | threads.cpp:163–165; ultra64.h:42 |
| T-06 | Descarte de threads destruídas | Verificar consistência do `context == nullptr` | Análise de `osDestroyThread` (threads.cpp:648–657): remove de `t->queue` antes de anular o contexto | **APROVADO** com observação: o ramo de descarte é defensivo, quase inalcançável; `run_next_thread` (threads.cpp:462) não tem essa guarda | threads.cpp:648–657, 462 |
| T-07 | Pump para no primeiro resume | Verificar se as demais threads ficam na fila | Análise threads.cpp:165–170 (`return 1` após `resume_thread`) | **APROVADO** | threads.cpp:169–170 |
| T-08 | Semântica de `wait_for_external_message_timed(rdram, 0)` | Confirmar não-bloqueio e que drena no máximo uma | `wait_dequeue_timed(0)` → `sema->wait(0)` = `tryWait() \|\| waitWithPartialSpinning(0)`: spin limitado; timeout 0 não bloqueia e restaura o contador quando falha | **APROVADO** (não bloqueia; drena no máximo 1 msg) | mesgqueue.cpp:483–494; lightweightsemaphore.h:495–498, 400–430 |
| T-09 | Descarte de mensagem em `do_send` falho | Verificar se mensagens confiáveis são preservadas | Análise: `wait_for_external_message_timed` ignora o retorno de `do_send` (mesgqueue.cpp:492) e não reenfileira; `dequeue_external_messages` reenfileira confiáveis (mesgqueue.cpp:414–421) | **REPROVADO**: perda de mensagem confiável no caminho do pump | mesgqueue.cpp:490–493 vs 414–421 |
| T-10 | Global `g_rdram` | Confirmar que o pump usa o mesmo rdram | `g_rdram` é definido em scheduler_tick.cpp:49 e atribuído em `init_scheduler_tick` (264); o pump recebe `g_rdram` (129–130) | **APROVADO** | scheduler_tick.cpp:49, 129–130, 264 |
| T-11 | Posição do pump em relação aos early-outs | Confirmar execução mesmo com `last==0` e ausência de rdram | Leitura: pump em 129–143, early-out `last==0` em 147; gate `g_rdram != nullptr` | **APROVADO** (roda antes; não roda sem rdram). Porém ver T-13: rdram fica pronto em `preinit` | scheduler_tick.cpp:129–147 |
| T-12 | Desktop intocado | Verificar que o pump e o monitor não afetam desktop | `#if defined(__ORBIS__)` em scheduler_tick.cpp:101–115 e 124–144; em threads.cpp o bloco 40–243 é ORBIS (inclui o pump, linhas 123–180) | **APROVADO** | threads.cpp:40, 243; scheduler_tick.cpp:101, 124 |
| T-13 | Armamento precoce do pump | Verificar quando o pump passa a poder agir | `init_scheduler_tick` é chamado em `preinit` (ultrainit.cpp:39), antes de qualquer `osCreateMesgQueue`/convidado | **INCONCLUSIVO**: pump armado no boot; efeito real depende de posts antes do mq ser válido (ver P-04) | ultrainit.cpp:33–39 |
| T-14 | Falha de run #10 vs. hipótese "hang" | Verificar se a run #10 era hang (processo vivo) ou abort | Leitura de `trace10/gate_log_20261130_024800.txt` 190–278 | **REPROVADO** para a hipótese do DEV: THROW síncrono (l.209) seguido de `[crash] uncaught exception std::runtime_error` e `signal=6 (ABRT)` (l.243–245). Os `~vi_retrace` (l.273–278) são do ring dump pós-crash | trace10 l.209, 243, 245, 273–278 |
| T-15 | Alcançabilidade do estado "todos estacionados e vivo" | Verificar se o pump pode agir antes do throw | Análise: todo park usa `run_next_thread`/`run_next_thread_and_wait` (do_recv, osStopThread, swap); se `running_queue` está vazia, lança `runtime_error` (threads.cpp:449) de forma síncrona, sem consultar `external_messages` | **REPROVADO**: o estado que o pump deveria cobrir não persiste; o throw precede qualquer tick de 50 ms | threads.cpp:419–449; mesgqueue.cpp:453–481 |
| T-16 | Deadlock residual com baton travado | Verificar comportamento e diagnóstico | Análise de scheduler_tick.cpp:129–143 (trace "skipped: baton busy owner=…", rate-limited 8 + 1/64) | **APROVADO** (não é regressão; owner aparece no log) | scheduler_tick.cpp:131–135 |

### 5. Problemas encontrados

**P-01 — CRITICAL — O pump não atua na falha observada; o boot aborta com `No runnable threads remain`**
- Descrição: no log de run #10 (presumido correspondente a "run #10": 6 threads, `parked_recv=5 self_parked=1`, censo perfeito), o último convidado estaciona em `osRecvMesg`, `run_next_thread` vê `running_queue` vazia e lança `std::runtime_error`. Não há catch para isso em threads convidadas (threads.cpp:504, 519 só capturam `thread_terminated`), e o processo termina com `signal=6 (ABRT)`. O monitor só roda a cada 50 ms; o throw é síncrono. Não existe janela de "processo vivo e todos estacionados" para o pump agir. A premissa do commit ("Run #10 showed exactly that: every thread parked, ~vi_retrace every 16 ms, nobody woken") não é sustentada pelo log: o `~vi_retrace` é posterior ao crash.
- Arquivo e linha: `threads.cpp:449` (throw), `threads.cpp:419–463` (run_next_thread, sem drenagem de `external_messages` antes do throw); `logs/console/trace10/gate_log_20261130_024800.txt:209, 243, 245, 273–278`.
- Como reproduzir: `grep -n "NoRunnable\|uncaught\|signal=6" logs/console/trace10/gate_log_20261130_024800.txt`.
- Esperado: a correção do commit deveria impedir o estado de zero threads executáveis (ou alcançar o pump antes do throw) em run #10.
- Observado: o throw ocorre na linha 209 e o abort na 243–245; o pump não tem como intervir.
- Nota: a falha é pré-existente (não é regressão do `e490549`), mas o commit a apresenta como resolvida. Se existir um log de run #10 diferente (com as linhas `[vi] drain/wake` de 563baf8), ele deve ser anexado; não foi encontrado nenhum log com `[vi]` na pasta de logs.

**P-02 — HIGH — Brecha no protocolo do baton: release do pump por store cego no caminho de wake; double-runner possível**
- Descrição: no ramo `pumped == 1`, o pump chama `resume_thread`, que executa `baton_release()` (`__atomic_store_n(&g_baton_owner, 0)`, threads.cpp:96–98, 414). Isso contradiz a garantia do commit ("release is compare_exchange(token -> 0), never a blind store"). O CAS só vale para o ramo "nada runnable" (threads.cpp:176–178). Além disso, na janela owner==0 (entre o release de um convidado e o claim do alvo), o pump pode:
  1. ganhar o CAS 0→token;
  2. ver na `running_queue` um thread que acabou de se inserir antes de liberar (`swap_to_thread`, scheduling.cpp:23, 30) e retomá-lo;
  3. ou o próprio alvo do handoff faz o claim, falha no CAS (owner==token), registra VIOLATION e faz store cego `owner=me` (threads.cpp:113–120).
  Em qualquer desses casos, o `resume_thread` do pump zera o baton por store cego enquanto um convidado está executando, e outro convidado é sinalizado e também executa: dois convidados rodando simultaneamente, com mutação concorrente de `running_queue`/`mq` (o `do_send` do pump roda sem exclusão real nesse caso).
- Arquivo e linha: `threads.cpp:96–98` (baton_release), `threads.cpp:169` e `:414` (store cego no wake), `threads.cpp:113–120` (claim com VIOLATION e store cego), `scheduling.cpp:23, 30`.
- Como reproduzir: não reproduzido em runtime (requer janela de microssegundos + tick de 50 ms com `external_message_pending()`). Reprodutível por análise; provável no trace como `[baton] VIOLATION owner=b0b0b0b0` seguido de dois `[thr] next=`/`body enter` concorrentes.
- Esperado: o pump deve liberar por CAS `token→0` antes do signal, e nunca retomar um thread cuja inserção coincidir com a janela; ou, se o CAS falhar, não sinalizar.
- Observado: store cego via `resume_thread`; ausência de verificação do dono antes de retomar.
- Severidade justificativa: HIGH (exclusão mútua do escalonador quebrada, corrupção de estado de jogo possível), mas ocorrência rara.

**P-03 — MEDIUM — Leitura fora do buffer no thread do monitor com cabeça de fila corrompida**
- Descrição: `thread_queue_pop` retorna `NULLPTR` quando a cabeça não é válida (threadqueue.cpp:394–397). O loop do pump (threads.cpp:163–165) faz `TO_PTR(OSThread, next)` e lê `t->context` sem checar `next != NULLPTR`. Em ORBIS, `TO_PTR(OSThread, 0)` resolve para `rdram[0x80000000]` (ultra64.h:42), fora do buffer de RDRAM, o que causa acesso inválido no thread do monitor e derruba o processo. O padrão já existe em `run_next_thread` (threads.cpp:452–462), então é pré-existente, mas o pump adiciona um novo sítio que roda a cada tick.
- Arquivo e linha: `threads.cpp:163–165`; `threadqueue.cpp:390–397`; `ultra64.h:42`.
- Como reproduzir: exige cabeça não nula inválida em `running_queue` (corrupção de memória do convidado). Por análise.
- Esperado: `if (next == NULLPTR) break;` antes da desreferência.
- Observado: desreferência sem guarda.

**P-04 — MEDIUM — Perda de mensagem confiável no caminho do pump (`wait_for_external_message_timed` descarta)**
- Descrição: `wait_for_external_message_timed` tira a mensagem da fila externa e chama `do_send(…, block=false)` ignorando o retorno (mesgqueue.cpp:490–493). Se o `do_send` falhar (fila cheia, ou `mq` inválido — guarda de kseg0/msgCount em do_send), a mensagem é perdida, inclusive as confiáveis (SP/DP/SI/AI/PI), que `dequeue_external_messages` reenfileira (mesgqueue.cpp:414–421). Antes do pump, esse caminho só era usado pelo tick e pelo pause/yield; agora o monitor o invoca a cada 50 ms, inclusive desde o `preinit` (ultrainit.cpp:39), quando posts a `mq` ainda não criados podem acontecer. Não há evidência nos logs disponíveis de `BAD mq_` (grep sem resultados), então o risco é inferido.
- Arquivo e linha: `mesgqueue.cpp:483–494`; contraste com `mesgqueue.cpp:360–421`; `ultrainit.cpp:33–39`.
- Como reproduzir: post confiável a um `mq` inválido ou cheio com o pump ativo; observar perda sem requeue.
- Esperado: reenfileirar confiáveis quando `do_send` falha (como em `dequeue_external_messages`), ou não drenar pelo pump quando o destino não é válido.
- Observado: descarte silencioso.

**P-05 — MEDIUM — Vazão do pump limitada a 1 mensagem / 50 ms (≈20/s) com cadência de VI em 60 Hz**
- Descrição: o pump drena uma mensagem por tick (mesgqueue.cpp:483–494 + threads.cpp:151–180) e acorda no máximo um thread. Mesmo que o caminho da falha seja alcançável, a recuperação por este caminho progride a ~20 entregas/s enquanto VI gera ~60/s. Não é deadlock, mas é um gargalo que pode ser confundido com hang no diagnóstico.
- Arquivo e linha: `scheduler_tick.cpp:120, 129–130`; `threads.cpp:162–179`.
- Como reproduzir: contagem de `[vi] monitor pump: drained ok, wakes=` ao longo do tempo (a cada 64 pumps).
- Esperado: drenar até esvaziar ou até um limite por tick, se a ideia é entregar o VI.
- Observado: uma por tick.

**P-06 — LOW — Ramo de descarte de threads destruídas é defensivo e inconsistente com `run_next_thread`**
- Descrição: o pump descarta entradas com `context == nullptr` (threads.cpp:165–173), mas `run_next_thread` não tem essa guarda e faria `to_run->context->running` com contexto nulo (threads.cpp:462). Na prática `osDestroyThread` já remove da fila (threads.cpp:648–650), então o ramo é quase inalcançável. Não é falha, mas a consistência deveria ser uniforme.
- Arquivo e linha: `threads.cpp:165–173`, `threads.cpp:459–462`, `threads.cpp:648–657`.
- Esperado: uma única política de descarte em `thread_queue_pop`/`run_next_thread`.

**P-07 — LOW — Mensagem do commit inconsistente com o código: "release é CAS" e "__ORBIS__-only"**
- Descrição: o comentário e o commit afirmam que o release é CAS e que o pump é "__ORBIS__-only". O bloco do pump em threads.cpp (123–180) é ORBIS (dentro de 40–243), e isso está correto; mas a liberação do ramo de wake não é CAS (P-02). Documentação divergente do código, o que pode induzir revisões futuras ao erro.
- Arquivo e linha: `threads.cpp:136–140`, `threads.cpp:169`, `threads.cpp:414`.

**P-08 — INFO — Pump armado desde `preinit`, antes de qualquer convidado**
- Descrição: `g_rdram` é definido em `init_scheduler_tick` (scheduler_tick.cpp:264), chamado em `preinit` (ultrainit.cpp:39). O gate do pump só exige `g_rdram != nullptr` e `external_message_pending()`. Isso é consistente com o pedido do CTO, mas a ativação é mais cedo do que a descrição sugere ("entrega quando todas estacionadas"). Ver P-04.

**P-09 — INFO — Baton travado por convidado: diagnóstico adequado, mas só aparece com pendência**
- Descrição: o trace "monitor pump skipped: baton busy owner=…" só é emitido quando `external_message_pending()` é verdadeiro (scheduler_tick.cpp:129–135) e é limitado a 8 + 1/64 (≈3,2 s). O owner é impresso (0x8xxxxxxx = convidado). Diagnosticável. Não é regressão: o mesmo hang existia antes.

**P-10 — INFO — Desktop permanece intocado**
- Descrição: confirmado (T-12). Nenhuma mudança fora de `#if defined(__ORBIS__)`.

### 6. Riscos identificados
- **Falha não resolvida (P-01):** o boot continua abortando na mesma condição. Enviar para install+run produz, com alta probabilidade, o mesmo ABRT de run #10, gastando um ciclo de hardware com a premissa errada.
- **Exclusão mútua do escalonador (P-02):** dois convidados concorrentes podem corromper `running_queue`, `OSMesgQueue` e o estado do jogo. Sintoma difícil de diagnosticar (corrupção silenciosa), agravado pelo fato de o pump aumentar a frequência de claims com `owner==0`.
- **Leitura inválida no monitor (P-03):** derruba o processo por um caminho novo e fora do fluxo normal.
- **Perda de confiáveis (P-04):** SP/DP/AI/PI pode ser descartado; o sintoma é um lost-wakeup depois, longe da causa.
- **Mascaramento de falha (P-05):** a vazão reduzida pode fazer um progresso lento parecer hang, desviando o diagnóstico.

### 7. Recomendações

Ao DEV:
1. Não ativar o pump como solução de run #10 até que P-01 esteja resolvido. A falha observada ocorre em `run_next_thread` (threads.cpp:449), não no monitor.
2. Investigar a causa do `NoRunnable` em run #10: quais convidados estão em `parked_recv` e se alguma mensagem externa pendente deveria tê-los acordado antes do último park. Uma opção a avaliar: em `run_next_thread`, antes de lançar, drenar `external_messages` (o thread que estaciona ainda detém o baton, então a chamada é legal) e reverificar `running_queue`. Atenção: se a fila externa estiver vazia e não houver nada pendente, o throw continua correto; se houver posts host atrasados (`send_external_message_after`, mesgqueue.cpp:507–523), o throw é falso. Essa é uma decisão de projeto para o CTO.
3. Corrigir P-02: liberar o baton no ramo de wake por CAS `token→0` antes do signal (sem `baton_release` cego), e não retomar se o CAS falhar.
4. Corrigir P-03: checar `next != NULLPTR` antes de `TO_PTR`.
5. Corrigir P-04: em `wait_for_external_message_timed` (ou no pump), reenfileirar mensagens confiáveis quando `do_send` falhar, ou não drenar quando o destino não estiver válido.
6. Corrigir a documentação do commit (P-07) e alinhar o descarte de threads com `run_next_thread` (P-06).
7. Anexar o log de run #10 que contém as linhas `[vi]`/`[baton]` de 563baf8, se ele existir e for diferente de `trace10`.

Ao CTO:
8. Confirmar o mapeamento "run #10 = trace10". O log não contém `[vi]` (portanto é anterior à instrumentação de 563baf8) e termina em abort. Se a análise do DEV depende de outra run, ela precisa ser anexada antes de qualquer decisão.
9. Decidir a política para `NoRunnable` quando há posts host possivelmente em voo: abortar (como hoje) ou esperar bloqueando (vira hang, o que exige timeout e diagnóstico próprio).

### 8. Status final

**FAIL**

Recomendação: **DEVOLVER** ao DEV. **Não** seguir para install+run com este commit.

Justificativa resumida:
- Item 1 (protocolo do baton): REPROVADO — P-02 (store cego no wake; janela com `swap_to_thread`).
- Item 2 (drain): PARCIALMENTE APROVADO — termina e para no primeiro resume, mas tem P-03 (desreferência de `NULLPTR`) e P-06.
- Item 3 (`wait_..._timed(rdram, 0)`): PARCIALMENTE APROVADO — não bloqueia e `g_rdram` é o mesmo global; mas descarta confiáveis (P-04).
- Item 4 (ordem dos early-outs): APROVADO quanto à ordem; armamento em `preinit` sujeito a P-04/P-08.
- Item 5 (deadlock residual com baton travado): APROVADO como não-regressão e diagnosticável (P-09).
- Item 6 (desktop intocado): APROVADO (P-10).
- Item 7 (build): não auditado, por instrução.
- Eficácia (além dos 7 itens): REPROVADO — P-01 (CRITICAL): o estado que o pump deveria cobrir não ocorre; o log de run #10 é um abort síncrono.
