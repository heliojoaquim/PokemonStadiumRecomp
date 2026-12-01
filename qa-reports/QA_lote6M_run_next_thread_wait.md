## QA REPORT

### 1. Identificação
- Tarefa: Auditoria da correção estrutural "run_next_thread espera host events" (lote 6.M)
- Componente: N64ModernRuntime (submódulo `lib/N64ModernRuntime`, branch `ps4/phase-5.3`), `ultramodern/src/threads.cpp`, `ultramodern/src/mesgqueue.cpp`, `ultramodern/src/scheduling.cpp`, `ultramodern/src/scheduler_tick.cpp`
- Escopo: diff `e490549 → 144ac43` (153 inserções / 44 remoções; 2 arquivos). Working tree do submódulo limpo no momento da inspeção.
- Referência: `docs/reference/conker-ps4/` (INDEX.md lido; nenhum trecho de scheduler/mensagens é tratado lá, portanto não serviu de comparação para estes itens)
- Data da auditoria: 30/11/2026

Observação de método: o git do repositório principal rejeita o diretório por "dubious ownership"; a inspeção foi feita no submódulo com `git -c safe.directory=*` (sem alterar config global). Nenhum arquivo de produção foi modificado. Nenhum build ou execução foi realizado (ver seção 4).

### 2. Resumo executivo
A mudança implementa a decisão do CTO: sob `__ORBIS__`, quando `running_queue` esvazia, a thread que segura o baton espera (`wait_for_external_message_timed(…,100)` em loop) por host events, em vez de lançar `NoRunnable`. O caminho feliz (um VI post acorda um receiver parked, que é enfileirado e recebe o handoff) está correto na leitura estática, incluindo o caso em que a própria thread-waiter é o receiver. O release do baton por CAS e a correção do pump (checagem de NULLPTR e release do próprio token) estão corretos.

Porém a auditoria encontrou **dois defeitos bloqueantes** e um conjunto de riscos:
- **(a)** O caminho de fim de corpo de thread (`run_game_thread`, linhas 631-633) entra no waiter com `self->context == nullptr`. O waiter então chama `osDestroyThread(NULLPTR)`, que lança `thread_terminated` **fora de qualquer try**. Resultado: `std::terminate` após 100 ms sem entrega. A garantia afirmada no commit ("destroy while waiting propagates cleanly") não se sustenta.
- **(b)** Mensagem confiável para fila cheia (ou corrompida) gera um **spin quente sem dormir e sem progresso**: `deliver_or_requeue` re-enfileira e a próxima volta do waiter a retira de novo imediatamente. Nenhum throw, nenhum crash, nenhum dump: o processo fica preso em silêncio. A troca do `NoRunnable` (falha rápida e visível) por essa espera transforma um deadlock detectável em hang invisível.

Além disso: o desktop **não** está "intocado" (`deliver_or_requeue` é incondicional e afeta `pause_self`, que o recompilador emite no código do jogo); e a instrumentação prevista **não** basta para concluir que a entrega VI funcionou e o jogo prosseguiu.

**Status final: FAIL.**

### 3. Arquivos analisados
Todos em `lib/N64ModernRuntime/ultramodern/src/` salvo indicação:
- `threads.cpp`: baton (L85-148), `kMonitorBatonToken`/`ultramodern_monitor_pump` (L168-213), `handoff_wait` (L237-256), `resume_thread` (L477-487), `run_next_thread` (L489-554), `run_next_thread_and_wait` (L556-562), `run_game_thread` (L572-641), `osStopThread` (L711-727), `osDestroyThread` (L729-749), `no_runnable_throw` (~L278-310)
- `mesgqueue.cpp`: `post_rcp_event` (L328-352), `deliver_or_requeue` (L360-374), `dequeue_external_messages` (L378-455), `wait_for_external_message` (L471-499), `wait_for_external_message_timed` (L501-512), `do_send` (L565-680), `do_recv` (L682+)
- `scheduling.cpp`: `pause_self` / `yield_self` / `yield_self_1ms` (L56-72)
- `scheduler_tick.cpp`: `monitor_func` (L117-144, pump), slow path (L238)
- Chamadores verificados por grep em `N64Recomp/` (`emit_pause_self`) e `ultramodern/` (`run_next_thread_and_wait`: osStopThread, do_send, do_recv)
- Diff completo `e490549..144ac43` (ver mensagem do commit para a intenção declarada)

### 4. Testes executados

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Inspeção do diff | Validar mudanças e intenção | `git diff e490549 144ac43` + leitura do código completo nos trechos acima | **Aprovado** (leitura) | Seção 5 |
| T-02 | Análise de chamadores de `run_next_thread` | Descobrir se algum caminho entra no waiter com `context==nullptr` | grep de `run_next_thread(`, `catch (…thread_terminated)` | **Reprovado** (T-02 expõe o item P-01) | threads.cpp L559, L595, L610, L633 |
| T-03 | Análise de alcance de `do_send` com falha | Verificar se a falha muta a fila (duplicação) e quando retorna `false` | leitura de `do_send` | **Aprovado**: falha retorna antes de qualquer escrita (L596 `fail`, L631 NOBLOCK full) | mesgqueue.cpp L581-597, L616-632 |
| T-04 | Análise de spin do waiter | Verificar se há volta sem bloqueio e sem progresso | simulação mental de `deliver_or_requeue` com destino cheio/corrompido | **Reprovado** (P-02) | mesgqueue.cpp L360-374, threads.cpp L520 |
| T-05 | Análise de janela release→signal | Verificar perda de sinal e concorrência com o pump | leitura de `resume_thread`, `run_next_thread`, `ultramodern_monitor_pump` | **Aprovado quanto a perda de sinal; reprovado quanto a concorrência** (P-03) | threads.cpp L178-213, L477-487, L543-553 |
| T-06 | Análise de cobertura de log | Verificar se a instrumentação do objetivo aparece | leitura dos `psr_trace*` do waiter e de `do_send`/`dequeue_external_messages` | **Reprovado** para o objetivo do próximo run (P-05) | threads.cpp L510-532; mesgqueue.cpp L426, L449, L672 |
| T-07 | Análise de vazamento para desktop | Verificar se o comportamento novo fica sob `__ORBIS__` | leitura de `deliver_or_requeue` e chamadores | **Reprovado** (P-04) | mesgqueue.cpp L360 (sem guarda), scheduling.cpp L56-59 |
| T-08 | Teste automatizado / execução no PS4 | Confirmar comportamento em runtime | — | **NÃO EXECUTADO / BLOCKED** | Ver nota abaixo |

Nota sobre T-08: o caminho `__ORBIS__` não compila nem executa em desktop, e a validação exige hardware PS4 (proibido nesta auditoria: sem execução no console). Nenhum teste automatizado existente cobre `run_next_thread`/`deliver_or_requeue`. **Todas as conclusões sobre comportamento são estáticas (leitura de código), não empíricas.** Nenhum resultado de teste foi inventado. Os itens que dependem de execução estão marcados como não verificados.

### 5. Problemas encontrados

Os itens abaixo respondem às perguntas 1-6 do pedido.

#### P-01 — Fim de corpo de thread: `thread_terminated` escapa de `run_game_thread` (process terminate)
- **Severidade: HIGH**
- **Arquivo/linhas:** `threads.cpp` L631-633 (chamada `run_next_thread` fora de try), L526-527 (`osDestroyThread(NULLPTR)` no waiter), L735-736 (`throw thread_terminated` quando `t_ == thread_self`), L593-611 (únicos `catch`, ambos antes da linha 631).
- **Descrição:** `run_game_thread` faz `self->context = nullptr; run_next_thread(...)` quando o corpo da thread termina sem swap de contexto. Esse é o **único** chamador de `run_next_thread` fora de `try`. Ao entrar no waiter, `self->context == nullptr` é verdadeiro **por construção**. Se nenhuma thread ficar runnable no primeiro ciclo de 100 ms, o waiter chega a L526, chama `osDestroyThread(NULLPTR)`, que faz `throw thread_terminated{}` (L736) — exceção não capturada em `run_game_thread` → `std::terminate`.
- **Sobre o commit:** a mensagem afirma que "a destroy while waiting is detected through self->context == nullptr and re-entered via osDestroyThread(NULLPTR), whose thread_terminated propagates through the existing destroy path". Essa afirmação está errada para o caminho de fim de corpo: não há "destroy durante espera" possível aqui, porque o próprio waiter detém o baton e nenhum outro guest roda para destruir a thread. O único caso em que `context==nullptr` no waiter é o fim de corpo, e nele a exceção não tem handler.
- **Estado anterior:** o mesmo caminho lançava `runtime_error` imediatamente, também não capturado → também `terminate`. Portanto **não é regressão de desfecho**, mas o fix declara tratar o caso e não o trata; o atraso de 100 ms passa a ser "sorte" (se uma mensagem acordar alguém dentro desses 100 ms, o jogo continua).
- **Como reproduzir (estático):** em `run_game_thread`, fazer o corpo retornar com todos os demais parked e sem host message nos próximos 100 ms.
- **Esperado:** a thread que terminou libera o baton, o escalonador segue (ou fica esperando host events sem lançar).
- **Observado (por leitura):** `thread_terminated` sai de `run_next_thread` → `run_game_thread` (sem catch) → terminate.

#### P-02 — Spin quente silencioso com mensagem confiável para fila cheia/corrompida (livelock)
- **Severidade: HIGH**
- **Arquivo/linhas:** `mesgqueue.cpp` L360-374 (`deliver_or_requeue`: reenfileira sem backoff), L508 (`wait_dequeue_timed` retorna imediatamente se há item), L616-632 (`do_send` NOBLOCK: retorna `false` em fila cheia), L581-597 (`fail()` em ponteiro inválido: retorna `false`); `threads.cpp` L516-534 (loop sem sleep quando a entrega falha).
- **Descrição:** na volta do waiter, `wait_for_external_message_timed(100)` retira o item, `deliver_or_requeue` tenta `do_send`, falha (fila cheia ou corrompida) e reenfileira o item (não-coalescível). A volta seguinte, `wait_dequeue_timed` retorna **imediatamente** com o mesmo item → nova falha → repetição. Não há sleep, não há limite de tentativas, `running_queue` continua vazia, o loop nunca sai.
- **Por que a fila cheia é permanente:** com todas as threads parked, nenhuma consome a fila cheia (um receiver parked seria acordado por qualquer send). Logo a situação é um deadlock real, que antes produzia `NoRunnable` (visível, com census e ring dump) e agora produz um livelock de CPU 100%.
- **Sobre "destroyed guest queue" (pergunta 3b):** essa hipótese **não** causa spin. Uma fila de guest destruído continua com memória válida; `do_send` a aceita (não cheia) e a mensagem fica enfileirada sem spin. O spin só ocorre com alvo **cheio** ou **corrompido** (`fail()`).
- **Sobre "rate-limit esconde tudo" (pergunta 3b):** a afirmação é parcialmente incorreta. Em spin quente, o log de 1/64 voltas dispara com alta frequência (flood, não ocultação). Mas o log não distingue spin de progresso: `drained=0 pending=1` se repete. Além disso, em `do_send` o ramo NOBLOCK-cheio registra `OP_DO_SEND_DROP` a cada volta, sobrescrevendo o ring e o qstate.
- **Corrupção (ramo `fail`):** `fail()` faz `fprintf(stderr)` a cada chamada sem limite; o dump pós-morte é one-shot. Em PS4, stderr pode não entregar (INDEX.md, fato 3), então a evidência fica invisível.
- **Como reproduzir (estático):** queue OSMesgQueue cheia (msgCount), nenhuma thread parked em recv nela, todas as demais parked, e um host post reliable para essa fila.
- **Esperado:** falha rápida e visível (throw NoRunnable com census) ou espera com backoff e log de watchdog.
- **Observado (por leitura):** loop hot sem bloqueio, sem limite, sem throw.

#### P-03 — Janela release→signal: pump pode roubar o baton e sinalizar uma segunda thread (execução concorrente)
- **Severidade: MEDIUM** (pré-existente; ampliada pelo novo caminho de handoff)
- **Arquivo/linhas:** `threads.cpp` L551 (`baton_release` no waiter), L553 (`signal`), L178-213 (pump: CAS 0→token L180; pop L192; `signal` do alvo L207-210), L134-147 (claim com VIOLATION e overwrite L147).
- **Resposta à pergunta 2:**
  - **Perda de sinal / receiver esperando signal que não vem:** **não ocorre**. O sinal ao receiver é emitido pelo próprio releaser logo após o release e o semáforo é contador; o pump nunca escolhe o receiver como alvo, porque ele já foi retirado de `running_queue` (L543) antes do release. O pump só sinaliza o alvo que ele próprio retirou.
  - **Concorrência (o problema real):** se o pump CAS 0→token na janela, (i) o receiver reporta VIOLATION e sobrescreve o owner (L147), e o release CAS do pump falha inofensivamente; mas (ii) se `running_queue` ainda tiver outra thread runnable, o pump sinaliza essa segunda thread → **duas threads guest executam simultaneamente**. Além disso, o `do_send` interno do pump (L186) pode mexer em filas de mensagem enquanto o receiver já executa código guest.
  - O comentário L163-167 documenta a janela, mas só analisa o release CAS do monitor; **não** cobre o `signal` da segunda thread pelo pump. O risco está subestimado no comentário.
- **Como reproduzir:** difícil (janela de microssegundos, tick do monitor a 50 ms). Detecção: contador `g_baton_violations` > 0 com `site=resume`.
- **Esperado:** nenhuma thread guest concorrente.
- **Observado (por leitura):** possível.

#### P-04 — Desktop afetado por `deliver_or_requeue` (contradiz "desktop intocado")
- **Severidade: MEDIUM**
- **Arquivo/linhas:** `mesgqueue.cpp` L360-374 (sem `#if __ORBIS__`), chamado de `wait_for_external_message` (L471-499, ramo não-COSIM e COSIM) e `wait_for_external_message_timed` (L501-512); chamadores em `scheduling.cpp` L59-70 (`pause_self`, `yield_self`, `yield_self_1ms`); `pause_self` é emitido pelo recompilador (`N64Recomp/src/cgenerator.cpp` L663-664, `recompilation.cpp` L1189) → código de jogo, válido em desktop.
- **Descrição:** no desktop, um reliable que falha no `do_send` antes era **descartado** (comportamento anterior, já errado). Agora é **reenfileirado** e `pause_self` (`while(true)`) recai no mesmo spin quente de P-02 enquanto o alvo estiver cheio. Não é hang (outras threads desktop seguem), mas é mudança de comportamento e custo de CPU não anunciados.
- **Resposta à pergunta 5:** o `no_runnable_throw` do desktop é equivalente ao throw anterior (mesma mensagem, mesmo `scheduler_trace_mark(124)`), então essa parte **está preservada**. O vazamento está em `deliver_or_requeue`.
- **Esperado:** desktop com comportamento idêntico ao de e490549, ou mudança documentada e aprovada.

#### P-05 — Instrumentação insuficiente para concluir a entrega VI e o progresso do jogo
- **Severidade: MEDIUM** (bloqueia a conclusão do próximo run)
- **Arquivo/linhas:** `threads.cpp` L522-524 (`break` acontece **antes** do log; a lap que entrega nunca é logada com `drained=1`), L529-533 (log rate-limited), L510-515 (anúncio global `g_empty_wait_announced`, nunca resetado); `mesgqueue.cpp` L426/L449 (`[vi] drain mq=` só em `dequeue_external_messages`), L360-374 (`deliver_or_requeue` **não loga nada**), L672-674 (`[vi] wake` rate-limited, formato `wake mq=%08x thread=%d wakes=%llu`); `threads.cpp` L547 (`[thr] next=` é `psr_trace` com orçamento).
- **Resposta à pergunta 6:** a cadeia prevista `post->ext` → `drained=1` → `drain mq=800a6cd0` → `wake thread=3` → `next=3`/body enter **não é garantida** pela instrumentação:
  1. `[vi] drain mq=800a6cd0` **não aparece** no caminho do waiter: o waiter usa `wait_for_external_message_timed` → `deliver_or_requeue`, que não registra drain. A linha só existe em `dequeue_external_messages` (bulk), que o waiter não chama. Falso negativo estrutural.
  2. `drained=1` não é logado na lap que entrega (o `break` vem antes do log). Só aparece em laps ociosas sem entrega, e então `drained` é **pouco confiável**: `pending_after != pending_before` também fica verdadeiro quando um VI post chega concorrentemente, e fica falso num requeue (decrementa e reincrementa).
  3. `[vi] wake` está rate-limited (8 primeiras + 1/64) e o texto real é `wake mq=… thread=…`, não `wake thread=3`. Pode não aparecer.
  4. `[thr] next=3` usa `psr_trace` com orçamento: pode ser suprimido.
  5. `[sched] all guests parked` é único **por processo** (flag nunca resetada); um segundo episódio não é anunciado.
  6. `[thr] body enter` prova que a thread começou, **não** que o jogo progrediu.
- **Conclusão:** a instrumentação atual **não basta** para concluir que a entrega VI funcionou e o jogo prosseguiu. Ela permite apenas inferir a cadeia `wake → next → body enter` quando as linhas por acaso não estão rate-limitadas.

#### P-06 — Espera indefinida sem watchdog: deadlock real vira hang silencioso
- **Severidade: MEDIUM**
- **Arquivo/linhas:** `threads.cpp` L516-534 (loop `for(;;)` sem limite de tempo total nem de tentativas).
- **Descrição:** um deadlock genuíno (ex.: thread aguardando evento que nunca será postado) antes gerava `NoRunnable` com dump em segundos. Agora o processo fica indefinidamente parado, com ~1 linha de log a cada 6,4 s e nenhum dump, nenhum crash handler (o mesmo risco que o comentário QA-6L-01 em L216-230 descreve para retry ilimitado).
- **Esperado:** watchdog com limite configurável que, ao estourar, registre dump do estado (census + ring) e falhe.

#### P-07 — Divergências menores entre commit/comentário e código; observabilidade de drop
- **Severidade: LOW**
- **Descrição:**
  - O commit e o comentário dizem "(a) drain first: `wait_for_external_message_timed(rdram, 0)` inside the loop". O código não tem esse drain; usa apenas a chamada de 100 ms (que também entrega 1 mensagem por volta). Sem efeito funcional, mas a documentação não bate com o código.
  - Em `deliver_or_requeue`, o descarte de coalescível não registra `OP_EXT_DEQ_DROP` nem log (o bulk registra). Re-enfileiramento também não registra `OP_EXT_DEQ_FULL`. Observabilidade inconsistente entre os dois caminhos.
  - Contador `g_empty_wait_laps` nunca resetado: após o primeiro episódio, o "primeiras 8 voltas" deixa de valer.
- **Esperado:** documentação alinhada e logs equivalentes nos dois caminhos.

#### P-08 — Release por CAS pode deixar owner obsoleto após overwrite de VIOLATION
- **Severidade: INFO**
- **Arquivo/linhas:** `threads.cpp` L113-120 (CAS), L147 (overwrite do owner em VIOLATION).
- **Descrição:** o release por CAS está correto nos três liberadores (guest via `baton_self`, pump com `kMonitorBatonToken`, waiter via `baton_self`) — resposta à pergunta 4. Porém, se um VIOLATION sobrescrever o owner com uma thread que depois não liberar, o owner fica apontando para ela: o CAS de release de quem deveria liberar falha, e o pump fica bloqueado para sempre (`CAS 0→token` nunca sucede). A versão anterior, com store cego, se autocorrigia. Nenhum caminho atual foi demonstrado nesse estado; é risco hipotético.
- **Esperado:** registrar o owner obsoleto (log) e avaliar recuperação.

#### P-09 — Modo COSIM (informativo)
- **Severidade: INFO**
- **Arquivo/linhas:** `mesgqueue.cpp` L503-506 (`ultramodern_cosim_deliver_due_rcp_events` retorna sem esperar) e L501-512.
- **Descrição:** em build COSIM, a espera de 100 ms pode retornar sem bloquear, gerando giro quente no waiter. Fora do alvo PS4 não-COSIM, mas vale saber se COSIM rodar em `__ORBIS__`.

#### Itens verificados sem defeito
- **Pergunta 1(e) — baton retido durante a espera:** o waiter nunca libera durante o loop; o pump não consegue claim (owner == self); o VI thread não reivindica (post_rcp_event é produtor puro, L328-352). **Correto.**
- **Pergunta 1(d) — `self == nullptr`:** callers de `run_next_thread` são todos guest (run_game_thread, run_next_thread_and_wait ← osStopThread/do_send/do_recv). O ramo é um fallback que lança via `no_runnable_throw`. Na prática é inalcançável por caminho guest. **Correto como fallback.**
- **Caminho "waiter é o próprio receiver":** `do_recv` insere `self` em `blocked_on_recv` antes de `run_next_thread_and_wait`; um host post para a fila de `self` faz `do_send` acordar `self` → waiter pops `self` → release → signal no próprio semáforo → `wait_for_resumed` retorna imediatamente. **Correto.**
- **Pergunta 3(a) — duplicação:** o item é removido da fila externa (`try_dequeue`) antes do `do_send`; quando `do_send` falha, não há escrita em `mq` (L596, L631). **Não duplica.**
- **Pergunta 4 — CAS nos três liberadores:** `baton_release_owned_by` (L113-120), pump libera o token antes de signal (L206), guest via `baton_self` (L123-125). **Correto** (ver P-08 para risco hipotético).
- **Pergunta 4 — "pump liberava baton_self() (=0)":** confirmado: o código de e490549 liberava via `expected = kMonitorBatonToken`; o novo código libera exatamente `kMonitorBatonToken` (L206). **Corrigido.**
- **Pergunta 1(c) — destruição durante espera:** como o waiter detém o baton, nenhuma outra thread guest pode destruir a thread enquanto ela espera. O caso só aparece no fim de corpo (ver P-01). Não há propagação limpa em nenhum outro caminho.

### 6. Riscos identificados
- **Livelock silencioso (P-02):** deadlock de fila cheia vira CPU 100% sem crash, sem dump. Piora diagnóstico e pode mascarar a causa real do bug original.
- **Terminate no fim de corpo (P-01):** crash do processo em um caminho que a mensagem de commit declara seguro.
- **Execução concorrente rara (P-03):** corrupção de estado de filas/threads, difícil de reproduzir e de atribuir.
- **Regressão desktop (P-04):** `pause_self` com mensagem reliable cheia: spin de CPU e mudança de semântica não validada.
- **Falsa conclusão no próximo run (P-05):** pode-se concluir "funcionou" olhando apenas `body enter`, ou "não funcionou" por falta de uma linha suprimida pelo rate-limit.
- **Hang indefinido (P-06):** bugs de deadlock deixam de ser detectados.

### 7. Recomendações

**Ao DEV (bloqueantes antes de qualquer execução em hardware):**
1. **P-01:** no fim de corpo, não entrar em espera com `context==nullptr`. Opção mínima: envolver a chamada de L633 em `try { run_next_thread(...) } catch (ultramodern::thread_terminated&) {}`, ou tratar explicitamente o caso "thread terminou" no waiter (sair do loop e liberar o baton, em vez de chamar `osDestroyThread`). Corrigir também a mensagem do commit.
2. **P-02:** na entrega falha de mensagem reliable dentro do waiter, não reenfileirar e retirar de novo na mesma volta. Opções: (a) sair do loop com backoff (`sleep` curto) e log; (b) se a fila alvo estiver cheia e ninguém estiver parked nela com todas as threads paradas, lançar `no_runnable_throw` (restaura a falha rápida). Limitar tentativas por mensagem.
3. **P-04:** restringir `deliver_or_requeue` ao caminho `__ORBIS__`, ou manter no desktop o comportamento de e490549 e documentar a mudança.
4. **P-05:** adicionar (i) log no ramo `break` do waiter com `thread`, número de voltas e `pending`; (ii) log não-rate-limited nas primeiras N entregas do waiter; (iii) log em `deliver_or_requeue` (entregue / reenfileirado / descartado); (iv) marcador de progresso (contador de frames ou de `ultramodern_vi_wakes()` periódico) para provar que o jogo avança.
5. **P-06:** watchdog de espera ociosa com limite configurável; ao estourar, dump de census + ring e falha.
6. **P-03:** corrigir o comentário L163-167 para cobrir o `signal` do pump, e considerar o pump não sinalizar alvo quando o baton foi reivindicado por VIOLATION (ou um re-check do owner antes do signal).
7. **P-07:** alinhar o commit/comentário ao código (drain inexistente), registrar drops no caminho single-message, resetar `g_empty_wait_laps` por episódio.

**Ao CTO:**
- Não recomendar a instalação deste build como "correção estrutural validada". O objetivo do próximo run **não** pode ser avaliado com a instrumentação atual (P-05).
- Antes de instalar no PS4, exigir: P-01 e P-02 corrigidos, testes de fila cheia e de fim de corpo (ver abaixo), e instrumentação de P-05.
- Testes sugeridos (ainda não executados): (i) thread termina com demais parked e sem host post — deve não dar terminate; (ii) post reliable para fila cheia sem receiver — deve falhar visivelmente ou fazer backoff; (iii) mesmo cenário em desktop — comportamento idêntico ao de e490549; (iv) contador `g_baton_violations` = 0 após N minutos de jogo.
- Confirmar, em hardware e apenas com autorização, a sequência de logs do objetivo, lembrando que `[vi] drain` não é emitido pelo caminho do waiter.

**Ações registradas para acompanhamento:** nenhuma correção foi aplicada por este QA (modo somente leitura, sem modificar código de produção).

### 8. Status final

**FAIL**

Justificativa: existem dois defeitos de severidade HIGH com evidência de leitura de código (P-01: terminate no fim de corpo; P-02: livelock silencioso com entrega reliable a fila cheia/corrompida) e um risco MEDIUM de execução concorrente (P-03) e de regressão desktop (P-04). Além disso, a instrumentação prevista não permite concluir o objetivo do próximo run (P-05). Testes em runtime não foram executados (BLOCKED para essa parte: exige ORBIS/hardware), o que impede declarar PASS.

Resposta direta à pergunta "a instrumentação basta para concluir que a entrega VI funcionou e o jogo prosseguiu?": **não**.
