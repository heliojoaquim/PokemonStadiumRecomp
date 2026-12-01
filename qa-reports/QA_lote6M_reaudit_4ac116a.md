## QA REPORT

### 1. Identificação
- Tarefa: Re-auditoria das 5 correções do FAIL anterior (`QA_lote6M_run_next_thread_wait.md`), commit runtime `4ac116a` ("ps4: end-of-body is not a destroy; bound the empty-queue wait; desktop untouched") sobre `144ac43`
- Componente: N64ModernRuntime (submódulo `lib/N64ModernRuntime`, branch `ps4/phase-5.3`), `ultramodern/src/threads.cpp`, `ultramodern/src/mesgqueue.cpp`
- Escopo: somente diff `144ac43 → 4ac116a` (121 inserções / 6 remoções, 2 arquivos) + contexto de chamadores e do protocolo de baton. Não re-verificado: ninja/eboot/strings/`__cxa_guard` (já verificados pelo CTO).
- Data da auditoria: 30/11/2026

Observação de método: o git do repositório principal rejeita o diretório ("dubious ownership"); a inspeção foi feita no submódulo com `git -c safe.directory=*` (config global intocada). Nenhum arquivo de produção foi modificado. Nenhum build, nenhum teste em runtime e nenhuma execução de console foram realizados. Todas as conclusões são **estáticas** (leitura de código).

### 2. Resumo executivo
As cinco correções foram aplicadas, mas a correção do **P-01 introduziu um defeito novo e bloqueante**, e o log de entrega do waiter (P-05a) é **código morto**.

- **P-01 (fim de corpo): NÃO resolvido, pior em um aspecto.** O waiter agora faz `return` imediato quando `self->context == nullptr` (threads.cpp:529-531). Esse `return` ocorre **antes** da aquisição de qualquer espera e **sem liberar o baton**. O chamador (`run_game_thread`, L699-728) segue para `exited++` e `cleanup_thread`, que **não** liberam o baton (`cleanup_thread`, L905-907). Resultado: `g_baton_owner` fica apontando para a thread morta, o pump (`ultramodern_monitor_pump`, CAS `0 → token`, threads.cpp:192) falha para sempre, e `scheduler_tick.cpp:130-134` só registra "monitor pump skipped: baton busy owner=…". Nenhum outro caminho libera o baton. Antes (144ac43) o caminho terminava com `std::terminate` visível; agora é um **congelamento silencioso e permanente** do processo. A mensagem do commit ("the monitor pump is the backstop that wakes whoever is still parked") está incorreta.
- **P-02 (spin quente): resolvido.** Backoff (yield após 4 voltas, sleep 9→50 ms após 8) e limite de 200 voltas + 30 s absolutos tornam o spin impossível.
- **P-04 (desktop): resolvido.** Sem `__ORBIS__`, `deliver_or_requeue` faz exatamente `do_send(...)` uma vez e ignora o resultado, igual a `e490549`.
- **P-05 (logs): parcial.** Os logs de requeue e de progresso estão corretos. O log `[sched] waiter delivered` é **inalcançável**: `do_send` insere o receptor em `running_queue` (mesgqueue.cpp:692 → scheduling.cpp:9) antes de logar, então o waiter sai pelo `break` (threads.cpp:546) antes da linha 556-565.
- **P-06 (watchdog): resolvido com ressalva de design.** O contador de voltas é zerado por entrega; o relógio de 30 s é absoluto (não zera por entrega sem wake).

**STATUS FINAL: FAIL.** O item novo (congelamento silencioso no fim de corpo) é bloqueante.

### 3. Arquivos analisados
Em `lib/N64ModernRuntime/ultramodern/src/`:
- `threads.cpp`: baton (L117-160), pump (L190-219), `resume_thread` (L489-499), `run_next_thread` (L501-622, em especial L513-597), `run_next_thread_and_wait` (L624-630), `run_game_thread` (L640-729), `osStopThread` (~L800-815), `osDestroyThread` (L817-837), `cleanup_thread` (L905-907), `no_runnable_throw` (L295-325)
- `mesgqueue.cpp`: `deliver_or_requeue` (L377-401), `dequeue_external_messages` (L403-480), `do_send` (cauda L690-707), `do_recv` (L709-735), guardas `#if` (L301-312, L378-400)
- `scheduling.cpp` (L3-11: `schedule_running_thread`)
- `timer.cpp` (L298-314: `sleep_milliseconds`)
- `scheduler_tick.cpp` (L102-141: consumo do pump)
- Versão desktop de referência: `git show e490549:ultramodern/src/mesgqueue.cpp` (`wait_for_external_message`, `do_send` direto)

### 4. Testes executados

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| R-01 | Diff 144ac43→4ac116a | Ler exatamente o que mudou | `git diff 144ac43 4ac116a -- threads.cpp mesgqueue.cpp` | **Aprovado** (leitura) | 121+/6-, 2 arquivos |
| R-02 | Rastreio do fim de corpo | Verificar o estado do baton e o fluxo pós-retorno do waiter | leitura de `run_game_thread` L699-728, waiter L529-531, `cleanup_thread` L905-907, `resume_thread`/`run_next_thread` L489-622 | **Reprovado** (novo achado N-01 / P-01a) | threads.cpp:529-531, 699-728, 905-907 |
| R-03 | Destruição durante espera: handler | Verificar se `thread_terminated` tem handler em todos os chamadores | grep de `run_next_thread(`/`run_next_thread_and_wait`; leitura de L663-679, L707-712 | **Aprovado** (handler existe), com ressalva de caminho inalcançável | threads.cpp:551-553, 678, 710 |
| R-04 | Tratamento de `runtime_error` no tail | Verificar re-throw (fail-closed) | leitura de L713-717 | **Aprovado** (re-throw presente), mas **inalcançável** no tail após N-01 | threads.cpp:713-717 |
| R-05 | Spin do waiter (requeue) | Verificar que a volta sem entrega não é quente | leitura de L540-596, `deliver_or_requeue` L377-401, `wait_dequeue_timed` (retorna imediato com item enfileirado) | **Aprovado** | threads.cpp:572-580 |
| R-06 | Limite de voltas/tempo | Verificar watchdog e reset | leitura de L538, L558-559, L586-595 | **Aprovado** com nota (relógio absoluto) | threads.cpp:538, 559, 589 |
| R-07 | Desktop byte-igual | Comparar `deliver_or_requeue` desktop com `e490549` | `git show e490549:...mesgqueue.cpp` L452-480 vs 4ac116a L398-400 | **Aprovado** (comportamento idêntico: `do_send` único, resultado ignorado) | mesgqueue.cpp:398-400 |
| R-08 | Log `[sched] waiter delivered` alcançável? | Verificar se `woke` ocorre com fila vazia | leitura de `do_send` L690-704, `schedule_running_thread` scheduling.cpp:9, L546 | **Reprovado** (código morto) | threads.cpp:546, 556-565; mesgqueue.cpp:692 |
| R-09 | Pump pode liberar dono obsoleto? | Verificar se outro mecanismo libera `g_baton_owner` após a thread sair | grep de `g_baton_owner`, `baton_release`, `baton_release_owned_by`, `ultramodern_monitor_pump`; leitura de `scheduler_tick.cpp:125-141` | **Reprovado** (nenhum mecanismo; confirma N-01) | threads.cpp:125-137, 192, 218; scheduler_tick.cpp:130-134 |
| R-10 | Guardas de plataforma / link | Verificar que `extern`/`#include` novos estão no bloco `__ORBIS__` | leitura de `#if` em ambos os arquivos | **Aprovado** | threads.cpp:13-21, 43-288, 503-603; mesgqueue.cpp:301-312, 378-400 |
| R-11 | Execução em runtime / hardware | Confirmar comportamento | — | **NÃO EXECUTADO / BLOCKED** (exige PS4; proibido nesta auditoria) | — |

Nota: nenhum teste automatizado existente cobre `run_next_thread`/`deliver_or_requeue`. Os resultados acima são de leitura estática; não foram inventados resultados de execução.

### 5. Problemas encontrados

#### N-01 (novo, substitui a conclusão de P-01a) — Fim de corpo com fila vazia: retorno sem liberar o baton → congelamento silencioso e permanente
- **Severidade: HIGH** (bloqueante; o processo para de progredir sem crash, sem dump e sem watchdog)
- **Arquivo/linhas:** `threads.cpp:529-531` (`return` sem `baton_release`); `threads.cpp:699-728` (chamador: `context = nullptr`, `run_next_thread`, `exited++`, `cleanup_thread`); `threads.cpp:905-907` (`cleanup_thread` só enfileira o contexto); `threads.cpp:192` e `threads.cpp:218` (pump: CAS `0 → token`, único meio de acordar parked); `scheduler_tick.cpp:130-134` (pump pulado com "baton busy owner=…").
- **Descrição:** no fim de corpo, `run_game_thread` zera `self->context` e chama `run_next_thread`. Se `running_queue` estiver vazia, o waiter entra no `if` da linha 513, passa por `self == nullptr` (não), e como `self->context == nullptr` faz `return` (L529-531). Esse `return` acontece **antes** do loop de espera e **sem** `baton_release()`. O baton foi adquirido em `baton_claim("entry")` (L671) e ainda pertence à thread que termina. Em seguida o chamador faz `exited++` e `cleanup_thread(ctx)`, e a thread host termina. Ninguém mais libera o baton:
  - `cleanup_thread` não toca no baton (L905-907);
  - o pump exige `g_baton_owner == 0` (L192) e nunca passa;
  - nenhum guest pode rodar, pois todos estão parked.
  Portanto nenhum host event jamais é entregue novamente: o jogo congela para sempre.
- **Contradição com o commit:** a mensagem diz que "the monitor pump is the backstop that wakes whoever is still parked". O pump está bloqueado exatamente pelo baton que a thread morta não liberou.
- **Comparação com 144ac43:** lá o mesmo cenário terminava em `std::terminate` após ~100 ms (visível). Em 4ac116a vira hang silencioso. Não é um crash a mais, mas perde o sinal de falha (regressão de diagnosticabilidade) e mantém o processo inutilizável.
- **Como reproduzir (estático):** thread de jogo com corpo que retorna enquanto todas as demais estão parked em `osRecvMesg`/sem mensagem pendente. Esperado: o baton é liberado e o escalonador/pump segue, ou falha visível. Observado (por leitura): `g_baton_owner` = ponteiro da thread morta; `[vi] monitor pump skipped: baton busy owner=…` repetido (rate-limited).
- **Correção mínima sugerida (ao DEV, não aplicada):** no ramo `return` de L529-531, chamar `baton_release()` antes do `return` (a thread não executa mais código guest; o pump pode então claimar o baton e entregar). Alternativamente, não retornar e usar o loop sem a checagem de destruição. Adicionar teste: "último corpo termina com demais parked e sem host post → processo não congela e o pump volta a claimar o baton".

#### P-01 (reclassificado) — Destruição durante espera / `thread_terminated` e `runtime_error`
- **Severidade: INFO** (verificado, sem defeito de handler)
- **(a)** Retorno no entry com `context == nullptr`: **estrutura correta** (chamador segue para `exited++`/`cleanup_thread`), **mas** o baton não é liberado (N-01, HIGH).
- **(b)** `osDestroyThread(NULLPTR)` no waiter (L551-553): o `thread_terminated` tem handler acima. Chamadores do waiter: `osStopThread`/`do_send`/`do_recv` via `run_next_thread_and_wait` (dentro do corpo, coberto pelo `try` de L675-679) e o tail (L707-712 captura `thread_terminated`). **Porém o caminho é praticamente inalcançável:** só ocorre se `self->context` mudar enquanto o waiter detém o baton, o que exigiria outro guest rodando; o comentário "destroy while waiting" está enganoso.
- **(c)** `runtime_error` no tail (L713-717): logado e relançado (fail-closed preservado). Porém, após a correção, o tail retorna na entrada do waiter, então esse `catch` também é **inalcançável** na prática (o watchdog não roda no tail).

#### P-02 (verificado) — Spin quente: RESOLVIDO
- **Severidade original: HIGH → residual LOW.**
- Voltas 1-4: sem espera extra. Volta >4: `sched_yield`. Volta >8: `sleep_milliseconds(min(laps, 50))` (9…49 ms, depois 50 ms). Limite: 200 voltas (≈ 8-9 s de sleep acumulado) e 30 s absolutos → `no_runnable_throw` com census + ring. Evidência: threads.cpp:572-596.
- **Residual LOW:** `delivered` zera `stall_laps` quando `pending` muda (threads.cpp:557-559). Uma post concorrente durante a janela da chamada de espera zera o contador, mas o limite absoluto de 30 s continua valendo. O spin não é mais ilimitado.

#### P-04 (verificado) — Desktop: RESOLVIDO
- `deliver_or_requeue` sem `__ORBIS__` executa `do_send(PASS_RDRAM m.mq, m.mesg, m.jam, false);` e ignora o resultado (mesgqueue.cpp:398-400), idêntico a `wait_for_external_message` em `e490549` (`do_send(...); return;`). O `run_next_thread` e o `run_game_thread` do desktop (`#else`, threads.cpp:598-603, 719-721) não foram alterados.

#### P-05 (verificado parcialmente) — Instrumentação
- **P-05a — `[sched] waiter delivered`: MEDIUM (código morto).** Está em threads.cpp:558-565 (ramo `delivered`), mas `woke` implica `running_queue` não vazia (mesgqueue.cpp:692 chama `schedule_running_thread`, que insere em `running_queue` em scheduling.cpp:9), então o `break` (L546-548) sai antes. A linha **nunca** é emitida. Para o objetivo de "wake → next → body enter", a evidência de entrega do waiter não existe; resta apenas `[vi] wake mq=… thread=…` em `do_send` (rate-limited) e `[thr] next=` (budgeted). **Correção sugerida:** registrar o log antes do `break`, ou mover a verificação de `woke` para antes da checagem de `running_queue`.
- **P-05b — `[vi] requeue reliable=1/0`: OK.** mesgqueue.cpp:387-396 e 394-397, sob `ORBIS` e `vi_trace_due`.
- **P-05c — `[sched] progress: switches=…`: OK.** threads.cpp:612-615, a cada 256 trocas, com `to_run->id`.
- **Nota INFO:** `g_last_wake_mq`/`g_last_wake_thread` (mesgqueue.cpp:696-697) são escritos sem atomics e lidos do waiter; é benigno para escrita de 32 bits, mas é uma corrida formal.

#### P-06 (verificado) — Watchdog: resolvido com ressalva
- `stall_laps = 0` em entrega (L559). `idle_start` é fixado uma vez na entrada (L538) e **não** é zerado por entrega. Assim, o relógio de 30 s conta também tempo em que houve entregas que não acordaram ninguém (ex.: VI coalescível entregue a fila sem receptor). Isso é coerente com "nenhuma thread ficou runnable por 30 s", mas é um **limite fixo de 30 s** que pode matar uma espera legítima e longa (ex.: IO de host). Como antes o caminho já lançava `NoRunnable` imediatamente, não é regressão. **Classificação: LOW/INFO.** Recomendo confirmar com o CTO se 30 s é o limite pretendido.
- O contador de voltas não conta voltas com progresso (zerado em entrega), conforme pedido.

#### Regressões (item 6)
- **Fluxo pós-retorno (exited++, cleanup):** completo estruturalmente (L724-728), mas sem liberação do baton (N-01).
- **Censo no throw:** continua correto: `no_runnable_throw` usa contadores brutos (L295-325); o `BlockedRecvGuard` (RAII) libera o contador em qualquer saída do `do_recv`.
- **Compilação/guardas:** `<chrono>`, `ultramodern_vi_wakes`/`last_wake_*` e `sched_yield` estão dentro dos blocos `__ORBIS__` corretos (R-10). Não compilei (sem toolchain ORBIS nesta auditoria).

### 6. Riscos identificados
- **Congelamento silencioso (N-01, HIGH):** término de corpo com todas as demais threads parked congela o jogo, sem crash e sem dump. Substitui um término visível por um hang opaco. Se o caminho for alcançável no jogo, o build não pode ir ao PS4.
- **Diagnóstico enganoso (P-05a):** o log de entrega do waiter nunca aparece; uma execução pode parecer "sem entrega" quando a entrega ocorreu.
- **Limite de 30 s (P-06):** pode interromper esperas legítimas longas.
- **Corrida formal em `g_last_wake_*` (INFO).**
- **Comentário/commit incorretos:** "destroy while waiting" e "pump is the backstop" não correspondem ao código.

### 7. Recomendações

**Ao DEV (bloqueantes):**
1. **N-01:** no ramo `self->context == nullptr` do waiter (threads.cpp:529-531), liberar o baton (`baton_release()`) antes do `return`, ou tratar o fim de corpo explicitamente sem reter o baton. Corrigir a mensagem do commit.
2. **P-05a:** mover o log `waiter delivered` para antes do `break` (ou para dentro de um ramo que execute com fila vazia), para que o log possa ser emitido.
3. Remover ou documentar o `osDestroyThread(NULLPTR)` do waiter como caminho defensivo inalcançável; atualizar o comentário "destroy while waiting".

**Ao CTO:**
- **Não instalar no PS4** enquanto N-01 não estiver corrigido e testado. Teste obrigatório (ainda não executado): "último corpo de thread termina com as demais parked e sem host post → o processo não congela; o pump volta a claimar o baton; a thread seguinte roda (ou falha visível)".
- Confirmar o limite de 30 s do watchdog (P-06) com a expectativa de esperas longas do jogo.
- A auditoria não pode ser concluída como PASS até que N-01 seja resolvido e um teste em runtime (ou ao menos de harness host, se existir) demonstre o fluxo.

**Pendências registradas:** nenhuma correção foi aplicada por este QA (modo somente leitura). Este relatório está em `qa-reports/`.

### 8. Status final

**FAIL**

Justificativa:
- **N-01 (HIGH, bloqueante):** o retorno antecipado do waiter no fim de corpo não libera o baton; o pump fica bloqueado para sempre e o processo congela sem sinal. A correção declarada do P-01 não é válida.
- **P-05a (MEDIUM):** o log de entrega do waiter é inalcançável.
- Demais itens resolvidos (P-02, P-04, P-05b/c, P-06 com ressalva LOW/INFO).
- Nenhum teste em runtime foi executado (BLOCKED para essa parte: exige PS4), o que impede declarar PASS.

**Recomendação:** não aprovar nem instalar este commit. O DEV deve corrigir N-01 (liberação do baton no retorno antecipado) e o log P-05a, e em seguida a re-auditoria deve refazer os itens 1(a) e 4.
