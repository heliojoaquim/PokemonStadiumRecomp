## QA REPORT

### 1. Identificação
- Tarefa: Re-auditoria (2ª rodada) das correções do DEV após o FAIL da rodada 1 (QA 6.L: C6a, C6b, C6c, C3a, QA-6L-04/05/06, itens INFO 07/08).
- Componente: `lib/N64ModernRuntime` (branch `ps4/platform-adapters`, commit `5d760b6`; diff `dd60230 -> 5d760b6`), `ultramodern/src/threads.cpp`; repo principal (branch `ps4/phase-5.3`, commit `537ae39`; diff `c6a3e05 -> 537ae39`), `ps4_game/main_ps4.cpp`.
- Escopo: revisão estática de diff + análise de caminhos de execução (threads, baton, handoff, semáforo vendorizado, trace de boot). Sem build, sem execução no console, sem modificação de código (conforme instrução).
- Data da auditoria: 30/11/2026

### 2. Resumo executivo
As correções implementam o que declaram. Os dois sites de handoff (`resume` linha 314 e `init` linha 548) passam por `handoff_wait`, que agora é limitado a 5000 tentativas e chama `std::abort()` com linha de diagnóstico. O baton não é mais liberado pelo caminho de destruição antes do claim, e não encontrei nenhum caminho de liberação executado por um não-dono em execução de guest (a única exceção, a thread primordial, opera com o baton livre). O self-test de semáforo está no lugar correto (após `install_crash_handlers`, antes de qualquer `std::thread`) e distingue falha global de `sem_init`/`sem_post`/`sem_trywait`/`sem_destroy`, mas não exercita `sem_wait`, que é o caminho real do handoff. A instrumentação distingue (a) e (c) de forma confiável. Para (b), distingue violação de baton e handoff abortado, mas **não distingue perda de wakeup que resulta em hang silencioso**, que é o sintoma mais provável de perda de handoff. Há também um risco de processo: o log `/data/psr_boot_trace.log` é aberto em `O_APPEND` e nada no código ou no procedimento documentado o trunca, então evidências de runs diferentes podem se misturar.

Nenhum achado CRITICAL ou HIGH. Os achados são MEDIUM/LOW/INFO e não bloqueiam o próximo passo, desde que a condição operacional (zerar o log antes do run) seja cumprida.

**Status: PASS WITH WARNINGS.** Recomendo SEGUIR para install+launch via MCP, com as condições da seção 7.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (diff completo `dd60230..5d760b6`; leitura integral das linhas 1-667)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (integral)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ultra64.h` (definição de `PTR`, linhas 15-47)
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/lightweightsemaphore.h` (linhas 166-425, vendorizado, somente leitura)
- `lib/N64ModernRuntime/ultramodern/src/scheduling.cpp` (integral)
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (linhas 120-289)
- `lib/N64ModernRuntime/ultramodern/src/ultrainit.cpp` (integral)
- `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (linhas 36-50)
- `lib/N64ModernRuntime/ultramodern/src/port_main.c` (verificado: bloco `#if 0`, não compilado)
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (linhas 725-1004, boot e `game_entry.entrypoint`)
- `ps4_game/main_ps4.cpp` (diff `c6a3e05..537ae39`; `capture_stdio_fd`, `install_crash_handlers`, `sem_self_test`, `main`)
- `docs/ps4_sdk_local_patches.md` (linha 24, referência ao log de boot)
- Busca de referências: `handoff_wait`, `baton_release`, `baton_claim`, `resume_thread`, `run_next_thread`, `PTR`, `psr_boot_trace`, `parked_excl_self`.

### 4. Testes executados

Não houve execução de binário nem de teste automatizado nesta rodada. O código é gated por `__ORBIS__` e não há toolchain PS4 neste ambiente de auditoria. Os testes abaixo são de análise estática e de rastreamento de caminhos de execução. Os itens marcados como "não executado" estão explicitados.

- **T1 — Cobertura do limite de handoff.** Objetivo: confirmar que todo `wait()` de handoff no caminho ORBIS é limitado. Procedimento: `grep` de `.wait(` / `handoff_wait` em `threads.cpp`. Resultado: APROVADO. Os únicos waits de `running`/`initialized` sob `__ORBIS__` são `handoff_wait(thread_context->running,"resume")` (L314) e `handoff_wait(ctx->initialized,"init")` (L548). Os `.wait()` diretos (L316, L550) ficam sob `#else` (não-PS4). Evidência: `threads.cpp:314,548,316,550`.
- **T2 — Semântica de falha do `LightweightSemaphore::wait()`.** Objetivo: verificar a premissa "failed wait restaura a contagem, nenhum token é consumido" (base da retentativa). Procedimento: leitura de `waitWithPartialSpinning` e `wait()`. Resultado: APROVADO para o caminho `m_sema.wait()==false` (L292-294 → L302-308: `oldCount<0` faz CAS `-1→0` e retorna `false`). Ressalva: o loop L302-309 pode girar sem fim se `oldCount>=0` e `sem_trywait` falhar (estado inconsistente contagem × sem_t). Ver QA-R2-02.
- **T3 — Unicidade e ordem do claim (C6c).** Objetivo: confirmar que o destroy-check precede o claim e que nenhum caminho libera o baton sem ser dono. Procedimento: rastreamento de todos os chamadores de `baton_release` (via `resume_thread` L349 e `run_next_thread` L395) e de `resume_thread`/`run_next_thread`. Resultado: APROVADO com nota. Destroy-check em L322-324 precede `baton_claim("resume")` em L328. Chamadores de `run_next_thread`: `run_game_thread` fim (L477, dono), `run_next_thread_and_wait` (L403, dono via `osStopThread`/mesgqueue). Chamadores de `resume_thread`: `resume_thread_and_wait` (L411, dono), `osStartThread` fora do jogo (L508, primordial, owner==0 neste ponto). O `scheduler_tick_impl` só chama `yield_to_any_queued` de dentro de thread guest (o monitor apenas seta `g_should_yield`). Evidência: `threads.cpp:322-328, 349, 395, 403, 411, 477, 508`; `scheduler_tick.cpp:182, 220, 276`; `scheduling.cpp:29, 50`.
- **T4 — Caminho de destruição sem claim (C6c).** Objetivo: confirmar que a remoção do `release` não produz falso positivo nem esconde anomalia. Procedimento: análise dos três cenários (destruída antes do body, destruída durante body, auto-destruição). Resultado: APROVADO. Destruída antes do body: `context` foi zerado por `osDestroyThread`, cai no `else` (L457-469), não claima nem libera; o destruidor é o dono atual e continua com o baton. Destruída durante body: sai via `thread_terminated` capturado em L454, `self->context != ctx` em L475, não chama `run_next_thread`, não libera. Auto-destruição: `osDestroyThread(self)` não zera `context`, cai em L475 e libera pelo caminho normal. Evidência: `threads.cpp:322-324, 444-477`.
- **T5 — Tipo do token do baton (QA-6L-05) e ABA.** Objetivo: verificar truncamento de `int32_t` e risco de ABA. Procedimento: `ultra64.h:37` define `PTR(x) int32_t` no ramo ativo (o `#if 0` é o ramo de nativo, nunca compilado). Resultado: APROVADO. `(int32_t)this_thread()` é identidade; o endereço é um offset guest em RDRAM, sem truncamento. ABA: analisado; o único cenário de colisão de endereço exige um host thread antigo ainda vivo e que claime ou libere, e esse thread não libera nem claima após ser destruído. Risco residual teórico: `if (expected == me) return;` (L110) mascararia uma colisão de dois threads vivos com o mesmo endereço; não observado nem alcançável pelo fluxo atual.
- **T6 — Self-test do semáforo (C6b / QA-6L-04).** Objetivo: avaliar se o self-test distingue `sem_init` quebrado de semáforo saudável. Procedimento: comparação dos argumentos com o vendorizado (`lightweightsemaphore.h:184` usa `sem_init(&m_sema,0,initialCount)` com `initialCount=0` por default, `:181`; o self-test usa `sem_init(&s,0,0)`), verificação de que a build é Release (CMake com `CMAKE_BUILD_TYPE=Release` nas instruções do `ps4_game`, implicando `-DNDEBUG`, e portanto `assert(rc==0)` compilado fora), verificação de ordem em `main` (L416 `install_crash_handlers`, L417 `sem_self_test`, L543 primeira `std::thread` de jogo). Resultado: APROVADO com ressalva de cobertura (QA-R2-03). A hipótese do assert morto no Release é válida e o self-test a cobre para `sem_init`. Ele não exercita `sem_wait`/`sem_timedwait`.
- **T7 — Trace síncrono e sobrevivência a abort.** Objetivo: confirmar que as linhas de diagnóstico sobrevivem a `std::abort`/SIGABRT. Procedimento: leitura de `ps4_trace.hpp` (`emit` faz open/write/close por linha, O_APPEND, L47-54). Resultado: APROVADO para durabilidade por linha. Ressalva: o arquivo nunca é truncado (QA-R2-04).
- **T8 — Handler de SIGABRT.** Objetivo: confirmar que `std::abort()` do handoff chega ao `crash_handler`. Procedimento: leitura de `install_crash_handlers` (main_ps4.cpp:257-268), que inclui `SIGABRT` e é chamado em L416, antes de qualquer thread. Resultado: APROVADO na análise de código. NÃO VALIDADO em hardware: a premissa de que `abort()` entrega SIGABRT ao handler na libc do PS4 não foi testada (QA-R2-05).
- **T9 — Caminho de NoRunnable (QA-6L-08).** Objetivo: verificar o que acontece quando o throw escapa. Procedimento: `run_game_thread` chama `run_next_thread` em L477 fora de `try`; `run_thread_function` (recomp.cpp:977-982) só captura `thread_terminated`. Resultado: o `runtime_error` escapa de `std::thread` → `std::terminate` → `abort` → SIGABRT → crash_handler. A evidência (linha `THROW`, ring tail, stack) é gravada antes do terminate. Comportamento aceitável como observação.
- **T10 — Caminhos de wait não cobertos por limite.** Procedimento: busca por `running.wait`, `initialized.wait` e waits de `sem_wait` fora de `handoff_wait` no caminho ORBIS. Resultado: nenhum wait de baton fora de `handoff_wait`. Os `sem_post` em `signal()` (lightweightsemaphore.h:245,252) são spin infinito sem log (já documentado pelo DEV). Ver QA-R2-01.
- **T11 — Compilação em build não-PS4 (não executado).** Observado que `sched_yield()` (L156) e `handoff_wait`/`baton_*` estão fora de `#if __ORBIS__`. Verificado no baseline `dd60230` que o `sched_yield` já era assim: não é regressão desta rodada. Não compilei o alvo desktop para confirmar, por falta de toolchain/autorização. Marcado como NÃO EXECUTADO.
- **T12 — Build e strings.** Não repetido, conforme instrução do CTO (ninja -n, sha256, strings e llvm-nm já verificados). Não executado por mim.

### 5. Problemas encontrados

**QA-R2-01 — Limite de handoff não cobre spins internos do vendorizado (risco residual documentado)**
- Severidade: MEDIUM
- Arquivo/linha: `thirdparty/concurrentqueue/lightweightsemaphore.h:245, 252` (`while (sem_post(&m_sema) == -1);`), `:302-309` (loop `while(true)` sem limite), `:333-340`; mitigação em `threads.cpp:123-137`.
- Descrição: `handoff_wait` só limita falhas que chegam a `wait()` retornar `false`. Se `sem_post` falha de forma persistente, o signalizador gira sem log e sem limite antes de qualquer `handoff_wait`. Se `sem_trywait` falha quando `count>=0`, o loop L302-309 também gira para sempre, sem marca.
- Como reproduzir: não reproduzido (requer condição de falha de plataforma). Caminho de análise: `signal()` com `oldCount<0` (lightweightsemaphore.h:407-416) → `sem_post` falha → spin.
- Esperado: nenhum hang silencioso; ou abort com diagnóstico.
- Observado (análise): hang silencioso possível, sem marca. O self-test (QA-R2-03) é a única evidência que pode revelar `sem_post` quebrado antes do hang.
- Ação: aceitar como risco residual (já documentado pelo DEV), mas o hang resultante precisa de watchdog externo (ver recomendações).

**QA-R2-02 — Hang silencioso não é distinguível de "handoff perdido" pela instrumentação (lacuna de diagnóstico)**
- Severidade: MEDIUM
- Arquivo/linha: `threads.cpp:139-158` (handoff_wait só loga quando `sem.wait()` retorna `false`); ausência de timeout.
- Descrição: se um wakeup se perde (signal consumido, ou thread-alvo que nunca é sinalizado), o alvo bloqueia em `sem.wait()` **sem retorno falso**. Nenhuma linha é escrita. O `[thr] next=` mostra o último alvo, mas não há marca de "esperando há X s". O ring só é despejado em `THROW` ou crash. Resultado: uma perda de handoff e um simples stall do jogo produzem o mesmo log (última linha = `[thr] next=`), sem terminal.
- Como reproduzir: condição real de perda de wakeup; não reproduzido aqui.
- Esperado: terminal distinguível (abort/log) em até N segundos sem handoff.
- Observado: nenhum terminal. A instrumentação não classifica (b) "handoff perdido" quando o sintoma é hang.
- Ação recomendada: ver seção 7 (`wait(timeout_usecs)` já existe no vendorizado, linha 371-373).

**QA-R2-03 — Self-test não exercita `sem_wait`/`sem_timedwait` (cobertura parcial de C6b)**
- Severidade: LOW
- Arquivo/linha: `ps4_game/main_ps4.cpp:373-408`; caminho real do handoff: `lightweightsemaphore.h:199` (`sem_wait`) e `:237` (`sem_timedwait`).
- Descrição: o self-test cobre `sem_init`, `sem_post`, `sem_trywait` (positivo e EAGAIN), `sem_destroy`. Não cobre `sem_wait`, que é a primitiva que bloqueia nos handoffs. Uma falha exclusiva de `sem_wait` passa pelo self-test como "OK", mas aparece depois como `handoff wait false errno=...` (o que ainda é distinguível, ver seção 7). Também roda só na thread primordial, não em host thread de guest.
- Como reproduzir: não aplicável sem falha de plataforma.
- Esperado: cobertura de `sem_wait` sem bloqueio (post seguido de wait com count=1).
- Observado: ausente.

**QA-R2-04 — Log de boot é append-only e não é zerado entre runs (risco de integridade das evidências)**
- Severidade: MEDIUM
- Arquivo/linha: `ultramodern/include/ultramodern/ps4_trace.hpp:47-54` (`O_WRONLY|O_CREAT|O_APPEND`); nenhuma truncagem em `main_ps4.cpp` ou nos scripts (busca por `psr_boot_trace` não retornou nenhum script de deploy). Nota: `gate_log.txt` é truncado (main_ps4.cpp:76), mas `psr_boot_trace.log` não.
- Descrição: o próximo run de console vai acrescentar ao arquivo de runs anteriores. As linhas `[sem] self-test`, `[thrw] ABORT`, `[baton] VIOLATION` e `[thr] THROW` de um run antigo podem ser lidas como se fossem do run atual, invalidando a discriminação (a)/(b)/(c). O cap de 8000 (`psr_trace`) também é cumulativo entre runs.
- Como reproduzir: rodar o binário duas vezes sem apagar o arquivo; comparar o conteúdo.
- Esperado: cada run com início identificável ou arquivo zerado.
- Observado: não há marca de início de run no `psr_boot_trace.log` (a marca `=== game run start` vai para `gate_log.txt`, não para este arquivo).
- Ação: zerar/renomear `/data/psr_boot_trace.log` antes do run (condição operacional, seção 7), ou gravar um marcador de run.

**QA-R2-05 — Entrega de SIGABRT ao crash_handler não validada em hardware (premissa C6a)**
- Severidade: MEDIUM
- Arquivo/linha: `threads.cpp:154` (`std::abort()`), `main_ps4.cpp:257-268` (handler para SIGABRT), `recomp.cpp` comentário de boot ("the console run dies with a bare SIGABRT").
- Descrição: o comentário no código de boot indica que runs anteriores morreram com SIGABRT "nu" (sem mensagem). Não há evidência de que o `crash_handler` foi executado naquele caso. A cadeia "abort → ring tail + stack" depende disso.
- Como reproduzir: no console, disparar `abort()` controlado e verificar `=== CRASH: signal=6 (ABRT)` no log.
- Esperado: linha `=== CRASH: signal=6 (ABRT)` e `=== RING` seguidos.
- Observado: não testado. Não é possível afirmar pelo código que o handler é chamado no PS4.

**QA-R2-06 — Comentário C3a incorreto: `stop_self` e `destroyed_before_start` são cumulativos, não vivos**
- Severidade: LOW
- Arquivo/linha: `threads.cpp:46-54` (comentário do census), `threads.cpp:459-468` e `:564`.
- Descrição: o comentário diz que os três casos "são contados separadamente" e que "o que sobrar" é o gap real. Porém `g_thr_stop_self` é um total de chamadas `osStopThread(self)` ao longo do run, não o número de threads paradas *agora*; `g_thr_destroyed_before_start` também é um total. Logo, a identidade `started - exited - 1 == parked` não pode ser fechada a partir do throw, porque não há contagem viva de threads paradas em `osStopThread`. A linha `THROW` imprime os crus (correto), mas o diagnóstico de "gap" prometido no comentário não é computável.
- Como reproduzir: análise; o throw imprime `stop_self=N` sem contagem viva correspondente.
- Esperado: contagem viva (inc/dec) de threads em `osStopThread`, ou comentário que diga que a identidade não é fechável.
- Observado: contadores crus impressos, comentário enganoso.

**QA-R2-07 — Comentário obsoleto em `mesgqueue.cpp` ainda referencia `parked_excl_self`**
- Severidade: LOW
- Arquivo/linha: `ultramodern/src/mesgqueue.cpp:42-44`.
- Descrição: a identidade "removida" continua documentada como invariante vigente. Não afeta execução, mas contradiz o diff.
- Esperado: remoção ou atualização do comentário.

**QA-R2-08 — QA-6L-07 (primordial fora do baton) confirmado; janela não quantificada**
- Severidade: LOW (INFO com verificação pendente)
- Arquivo/linha: `recomp.cpp:977-982` (`game_entry.entrypoint` roda na thread "Game Start", fora do baton); `threads.cpp:508` (`osStartThread` fora do jogo libera e sinaliza sem claim); `ultrainit.cpp:34` (`set_main_thread` marca `is_game_thread=true` nessa thread).
- Descrição: a thread primordial não claima nem é dona do baton, mas executa o `entrypoint` guest. Após `osStartThread(idle)` ela continua executando o restante do `entrypoint` (e `recomp_handle_tailcalls`) em paralelo com o idle. Essa janela não é vigiada pelo detector. Não verifiquei o código de máquina do `entrypoint` do Pokemon Stadium, então não sei se há guest code após o `osStartThread`. Achado correlato, pré-existente: como `is_game_thread` é true na primordial, `scheduler_tick_impl` (scheduler_tick.cpp:175-182, 187-220) pode invocar `check_running_queue`/`yield_to_any_queued` com `this_thread()==NULL`, o que faz `TO_PTR(OSThread, 0)` apontar para `rdram+0x80000000` (scheduling.cpp:44, scheduler_tick.cpp:276). Não é alterado por esta rodada.
- Como reproduzir: verificar no disassembly do `entrypoint` o que vem após a chamada de `osStartThread`; ou observar `[boot] entrypoint returned` (recomp.cpp:984) e confirmar que nada guest roda entre o `osStartThread` e esse marcador.
- Esperado: nenhuma execução guest na primordial após o handoff, ou a primordial documentada/claimada.

**QA-R2-09 — QA-6L-08 (NoRunnable escapa de `std::thread`) confirmado como observação**
- Severidade: INFO
- Arquivo/linha: `threads.cpp:384` (throw), `:477` (fora de try), `recomp.cpp:977-982`.
- Descrição: o throw termina em `std::terminate` → SIGABRT. A evidência é gravada antes (linha `THROW`, ring tail). Depende da premissa de QA-R2-05.

**QA-R2-10 — Risco de transiente em `handoff_wait` (5000 tentativas sem backoff)**
- Severidade: LOW
- Arquivo/linha: `threads.cpp:138-158`.
- Descrição: o vendorizado só retenta `EINTR`. Qualquer outro errno transitório (ex.: EAGAIN sob pressão) faz `sem.wait()` retornar `false` repetidamente; 5000 tentativas com `sched_yield` podem somar alguns milissegundos e abortar um jogo saudável. O trade-off é aceitável (o abort é diagnosticável pelo errno), mas precisa ser sabido.
- Esperado: registro do errno para decidir se o limite é adequado.

**QA-R2-11 — `[thr] start` e `[thr] body enter` passaram a `psr_trace_now` sem cap**
- Severidade: INFO
- Arquivo/linha: `threads.cpp:420, 446, 492, 521`.
- Descrição: cada um é por thread ou por osStartThread. Se o jogo chamar `osStartThread` com frequência alta, o arquivo cresce sem limite (cada linha é open/write/close). Não há impacto funcional observado.

### 6. Riscos identificados
- **Hang silencioso** (QA-R2-02, QA-R2-01): o sintoma mais provável de uma perda de handoff ou de um sem_t quebrado sem `sem_post` detectado é um hang sem marcador. O próximo run pode terminar sem evidência conclusiva, exigindo intervenção externa (timeout no console) para se obter a última linha.
- **Evidência contaminada entre runs** (QA-R2-04): sem zerar o log, a leitura pode atribuir a um run linhas de outro. Isso pode levar a uma correção errada do semáforo.
- **Abort não validado** (QA-R2-05): se SIGABRT não chega ao crash_handler no PS4, o "ring tail + stack" prometido não aparece e só sobra a linha `[thrw] ABORT`.
- **Falsa sensação de cobertura do self-test** (QA-R2-03): "self-test OK" não prova que `sem_wait` funciona.
- **Primordial sem baton** (QA-R2-08): janela de execução guest não vigiada; impacto pequeno se o entrypoint não executar guest após o handoff.
- **Diagnóstico de NoRunnable enganoso** (QA-R2-06): o comentário pode levar a leitura errada do census.

### 7. Recomendações

**Ao DEV (opcionais, não bloqueiam o console; nenhum alterei):**
1. Usar `sem.wait(timeout_usecs)` (já disponível em `lightweightsemaphore.h:371-373`) em `handoff_wait` com timeout de alguns segundos e logar `[thrw] handoff TIMEOUT site=... ` antes de retentar. Isso transforma a perda de wakeup de hang silencioso em linha de diagnóstico (fecha QA-R2-02).
2. Acrescentar a `sem_self_test` um `sem_wait` com count=1 após `sem_post` (não bloqueia) para cobrir `sem_wait` (QA-R2-03).
3. Gravar um marcador de run no `psr_boot_trace.log` (ex.: `=== run start <epoch> ===` em `main`) ou truncar o arquivo no início de `main` (QA-R2-04).
4. Corrigir o comentário em `threads.cpp:46-54` (contadores crus, identidade não fechável) e remover a menção a `parked_excl_self` em `mesgqueue.cpp:42-44` (QA-R2-06, QA-R2-07).
5. Registrar o errno em `handoff_wait` também no caminho de sucesso após retentativas, para medir transientes (QA-R2-10).
6. Verificar no disassembly do `entrypoint` o que segue `osStartThread(idle)` (QA-R2-08).

**Ao CTO (operacional, antes do próximo run):**
1. **Zerar ou renomear `/data/psr_boot_trace.log` antes de cada run** (QA-R2-04). Sem isso, a discriminação (a)/(b)/(c) não é confiável.
2. Definir um **timeout externo** para o run no console. Um hang sem marcador (QA-R2-02) não termina sozinho; sem o timeout não há como fechar o diagnóstico.
3. Na primeira execução, ler `=== CRASH: signal=6` no `gate_log.txt` se houver abort; se não houver e houver `[thrw] ABORT`, registrar que a validação do handler (QA-R2-05) ficou pendente.
4. Prosseguir para install+launch via MCP com as condições 1-3.

**Sobre a discriminação pedida (item 7 do escopo):**
- (a) **sem_t inválido**: DISTINGUÍVEL. Se for `sem_init`/`sem_post`/`sem_trywait`/`sem_destroy`, o self-test imprime `FAIL` ou `sem_init FAILED`. Se for só `sem_wait`, aparecem `handoff wait false errno=22 (EINVAL)` seguidas de `handoff ABORT` após 5000 tentativas. Única lacuna: o hang silencioso de `sem_post` (QA-R2-01) é coberto pelo self-test se `sem_post` falhar globalmente; uma falha intermitente não é coberta.
- (b) **handoff perdido**: PARCIAL. DISTINGUÍVEL quando há dupla claim (`[baton] VIOLATION`) ou claim que falha (`handoff ABORT`). NÃO distinguível quando o wakeup se perde e o alvo bloqueia sem retorno falso: o log termina sem marcador (QA-R2-02). É este caso que precisa do item 1 das recomendações.
- (c) **boot passa**: DISTINGUÍVEL pela ausência de `THROW`/`ABORT`/`CRASH` e pela presença de `[boot] entrypoint returned` e das linhas de `[thr] start`/`body enter`, desde que o log tenha sido zerado (QA-R2-04).

**Conclusão sobre suficiência:** a instrumentação é suficiente para decidir o próximo passo de correção nos casos (a), (c) e (b-com-violação/abort). Para (b-com-hang), ela não é suficiente sem o timeout de `handoff_wait` (recomendação 1) ou um timeout externo do run. Não bloqueia o install+launch, mas um hang sem marcador deve ser tratado como inconclusivo, não como "boot passou".

### 8. Status final

**PASS WITH WARNINGS**

Justificativa: os requisitos principais da rodada 2 foram atendidos. C6a (limite e abort nos dois sites), C6c (remoção do release no destroy, check antes do claim, sem liberação por não-dono em execução guest), C3a (contadores crus, linha do throw sem identidade derivada), C6b (self-test no lugar certo e com a ordem correta), QA-6L-05/06 (token de ponteiro sem truncamento, linhas de evidência promovidas) estão implementados como descritos. Os problemas remanescentes são MEDIUM/LOW/INFO e estão documentados. Não há CRITICAL nem HIGH.

Não declaro PASS porque: (i) o log de boot não é zerado entre runs (QA-R2-04), o que afeta a validade da própria evidência; (ii) a premissa de que SIGABRT chega ao crash_handler no PS4 não foi validada (QA-R2-05); (iii) um hang silencioso não é distinguido (QA-R2-02); (iv) testes de build e de execução não foram executados por mim nesta rodada (T11, T12 e qualquer teste no console).

**Recomendação ao CTO: SEGUIR para install+launch via MCP**, com as condições: zerar `/data/psr_boot_trace.log` antes do run, timeout externo, e tratar hang sem marcador como inconclusivo. As recomendações ao DEV (seção 7, itens 1-6) são melhorias de diagnóstico e podem ser feitas em paralelo, sem bloquear o run.

Não houve modificação de código de produção. Nenhum comando de console foi executado. Este relatório é o único arquivo criado (`qa-reports/`).
