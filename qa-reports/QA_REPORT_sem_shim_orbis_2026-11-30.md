# QA REPORT

### 1. Identificação
- **Tarefa:** Auditoria do shim de semáforo para `__ORBIS__` (substituição de `sem_t` por pthread mutex+condvar) e do teste de bloqueio no boot.
- **Componente:** `lib/N64ModernRuntime/thirdparty/concurrentqueue/lightweightsemaphore.h` (submódulo N64ModernRuntime, commit `d27abd2`); `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (comentários em `d27abd2`); `ps4_game/main_ps4.cpp` (commit principal `ca2ca4c`).
- **Escopo:** Análise estática do código, diffs, headers do bundle OpenOrbis, símbolos dos objetos compilados e das libs. **Sem execução de hardware nem de console.** Código de produção não modificado.
- **Data da auditoria:** 2026-11-30

> Observação de processo: a commit `d27abd2` está no submódulo `lib/N64ModernRuntime`, não no repositório principal. Os caminhos `thirdparty/concurrentqueue/` citados no pedido existem apenas dentro do submódulo.

### 2. Resumo executivo
A implementação do shim é **logicamente correta** na análise estática: não encontrei perda de wakeup, o contrato de tokens é consistente com o `LightweightSemaphore` do moodycamel, o ramo desktop não mudou (diff de 124 inserções e 0 remoções no header; `threads.cpp` alterado apenas em comentários), não há guards `__cxa_guard` nos objetos tocados e nenhum outro objeto da build importa `sem_*` além do próprio canário de boot.

Os pontos que **não podem ser fechados sem hardware** são:
1. O clock do deadline de `pthread_cond_timedwait` (o shim usa `CLOCK_REALTIME` absoluto com atributo padrão). A convenção POSIX/musl é compatível, mas a implementação do libkernel não está documentada no bundle. Se o padrão diferir, os timeouts de `wait_dequeue_timed` (timer, mesgqueue, events, thread cleaner) quebram.
2. O caminho de **expiração** do timeout não é testado em lugar nenhum. O teste de boot só cobre o caminho com sinal, que passaria mesmo com um deadline errado.

Nenhum defeito confirmado. Há riscos documentados e uma lacuna de teste importante.

**Status: PASS WITH WARNINGS** (somente para a análise estática). Isto **não** é aprovação de runtime. A recomendação é **SEGUIR para install+run**, com dois gates obrigatórios no hardware (seção 7).

### 3. Arquivos analisados
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/lightweightsemaphore.h` (versão do `d27abd2`; linhas 12–42 com a cadeia `#if`, 175–292 com o shim `__ORBIS__`, 330–540 com `LightweightSemaphore`)
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (linhas 96–170 `baton_*`/`handoff_wait`; 640–660 `thread_cleaner_func`)
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/blockingconcurrentqueue.h` (linhas 377–420, `wait_dequeue_timed`)
- `ps4_game/main_ps4.cpp` (diff do `ca2ca4c`: `sem_self_test`, `lightweight_sem_self_test`, `main`)
- Diffs: `git show d27abd2` (submódulo) e `git show ca2ca4c` (principal)
- Header do bundle: `OpenOrbis/PS4Toolchain/include/pthread.h`, `semaphore.h`, `bits/alltypes.h`, `orbis/_types/pthread.h`, `docs/MD/PS4 Libraries/Libkernel.md` (extraídos de `~/.cache/openorbis/toolchain-llvm-18.tar.gz` para `/tmp/qa_sem`)
- Objetos compilados: `ps4-game-build/ultramodern/CMakeFiles/ultramodern.dir/src/{threads,events,mesgqueue}.cpp.obj`, `ps4-game-build/CMakeFiles/ps4_game.dir/{main_ps4,ps4_thread_wrap}.cpp.obj`
- Libs: `orbis-sdk-v1/mesa/build-orbis/src/amd/vulkan/libvulkan_radeon.a`, `ps4-game-build/rt64/rt64.a`, `rt64-ps4-artifacts/rt64.a`, e todos os 507 `.obj/.a/.o` de `ps4-game-build`, `orbis-sdk-v1/mesa/build-orbis` e `rt64-ps4-artifacts`
- Logs: `PokemonStadiumRecomp/logs` (busca por linhas `[sem]`)

### 4. Testes executados

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Análise de fluxo do shim (wait/try_wait/timed_wait/signal) | Verificar corretude do contrato de tokens e ausência de lost wakeup (itens 1–3) | Leitura do código; comparação com `LightweightSemaphore::waitWithPartialSpinning`, `signal(delta)` e `tryWait` (lightweightsemaphore.h linhas 71–105, 416–470, 530–540) | **APROVADO** (com ressalvas em P-01 e P-05) | Análise abaixo, seção 5 |
| T-02 | Clock do deadline do `timed_wait` | Verificar se `CLOCK_REALTIME` absoluto é o clock esperado por `pthread_cond_timedwait` do libkernel (item 1) | Header do bundle: `pthread_cond_timedwait(..., const struct timespec*)` (absoluto, sem menção a clock); `pthread_condattr_setclock` existe, mas o shim não o chama; `Libkernel.md` não documenta o clock | **NÃO CONCLUSIVO / BLOQUEADO EM HARDWARE** | `OpenOrbis/PS4Toolchain/include/pthread.h:120,184`; `Libkernel.md` sem menção |
| T-03 | Símbolos `cxa_guard` nos objetos tocados (item 5) | Confirmar zero guards | `llvm-nm-18 <obj> \| grep -c cxa_guard` em mesgqueue, events, threads, main_ps4, ps4_thread_wrap | **APROVADO** (0 em todos os 5) | Saída de `qa-reports/tmp_sem_check.sh` |
| T-04 | Strings do handoff abort (item 3) | Confirmar que o abort/retry foi compilado fora no Orbis | `grep -c` de `handoff ABORT` e `handoff wait false` nos objetos; `threads.cpp.obj` (02:02:22) é posterior a `threads.cpp` (02:02:17) | **APROVADO** (0 ocorrências; objeto atual) | Saída de `tmp_sem_check.sh` |
| T-05 | Teste de bloqueio no boot presente no objeto | Confirmar que `main_ps4.cpp.obj` contém o teste novo (item 6) | `grep -c 'patched-lightweight'` no obj: 2 ocorrências (PASS e FAIL); objeto (01:58:19) posterior ao fonte (01:58:10) | **APROVADO** (presença) — execução **NÃO EXECUTADO** no hardware | `tmp_sem_check.sh` |
| T-06 | Consumidores de `sem_*` em toda a árvore de objetos (item 7) | Confirmar que só o canário usa `sem_*` | `llvm-nm-18 -u` em 507 `.obj/.a/.o` | **APROVADO** — único consumidor: `main_ps4.cpp.obj` (canário intencional). `libvulkan_radeon.a`, `rt64.a` (ambos) e `threads/events/mesgqueue/ps4_thread_wrap` com 0 | `tmp_sem_scan.sh`: `507` arquivos, saída `4 ps4-game-build/CMakeFiles/ps4_game.dir/main_ps4.cpp.obj` |
| T-07 | Isolamento do desktop (item 4) | Garantir que os ramos `_WIN32/__MACH__/__unix__` não mudaram | `git show d27abd2 --stat` (124 ++++, 0 ----) e leitura do diff de `threads.cpp` (apenas linhas de comentário `//`) | **APROVADO** | Diff do submódulo |
| T-08 | Includers do header (item 4, contagem) | Verificar o número de TUs afetadas | `grep -rl` de `lightweightsemaphore.h` (4 diretos) e de `blockingconcurrentqueue.h`/`ultramodern.hpp` (33 arquivos-fonte) | **INFORMATIVO** — o enunciado diz "20"; o método não foi reconciliado com o `build.ninja` | Seção 5 |
| T-09 | Evidência de hardware do teste novo | Verificar se o teste de bloqueio já rodou em console | `grep` de `[sem]` em `logs/` | **NÃO EXECUTADO** — só existe a linha FAIL do `sem_t` cru (boot #8); nenhuma linha `patched-lightweight` | `logs/` |
| T-10 | Teste de expiração do timeout (sem sinal) | Provar que `timed_wait` retorna false no prazo | — | **NÃO EXISTE / NÃO EXECUTADO** (lacuna) | P-01 |

Nenhum teste automatizado de unidade foi executado: o host harness citado no commit `d27abd2` não está no repositório, e a instrução proíbe instalar dependências ou executar no console.

### 5. Análise por item do pedido

**Item 1 — clock do `timed_wait` (CLOCK_REALTIME + cond_timedwait).**
- O shim faz `clock_gettime(CLOCK_REALTIME)`, soma o intervalo e chama `pthread_cond_timedwait` sobre um `pthread_cond_t` com atributo padrão (sem `pthread_condattr_setclock`). Isso é **exatamente a convenção POSIX** (deadline absoluto em `CLOCK_REALTIME` por padrão), e é também a mesma convenção que o caminho original `sem_timedwait` usava.
- O header do bundle não contém nenhuma indicação de que `pthread_cond_timedwait` espere timeout **relativo**. Ele recebe `const struct timespec*`, e `__REDIR` aponta para a versão time64. A hipótese "timeout relativo" do DEV **não é sustentada pelo header**, mas também não é refutada, porque a implementação do libkernel é binária e não está no bundle.
- **Não é possível confirmar offline** o clock padrão do cond do libkernel. Se ele for `CLOCK_MONOTONIC`, um deadline em epoch (≈1,78e9 s) vira um sleep de décadas. Se for maior que o REALTIME, o retorno é imediato e o resultado é um busy-loop.
- **Impacto de produção:** `wait_dequeue_timed` é usado em `timer.cpp:203`, `mesgqueue.cpp:410` (1 ms) e `:435` (`millis`), `events.cpp:1141` (1 ms) e `threads.cpp:655` (10 ms). Um deadline errado afeta esses loops inteiros.
- **Por que o teste de boot não pega isso:** o teste usa `wait(2 s)` com um sinal em 100 ms. Com deadline errado e sinal chegando, o waiter acorda e o teste dá **PASS**. O caminho de expiração nunca é exercido.
- **Veredito:** NÃO CONCLUSIVO. Severidade **HIGH (potencial, não confirmado)**. Ver P-01.

**Item 2 — `signal(c)` (signal c==1, broadcast c>1, `m_count += c`).**
- O contrato bate com `LightweightSemaphore::signal(delta)` (linhas 530–540): `m_sema.signal(toRelease)` é chamado só quando `oldCount<0`, com `toRelease ≥ 1`. Assim, `m_count` do shim conta exatamente os tokens liberados e ainda não consumidos.
- **Sem lost wakeup.** Todo waiter re-verifica `m_count` sob o mutex num `while`, e o incremento acontece sob o mesmo mutex. Os casos críticos:
  - Signal chega após o waiter ter testado `m_count` e antes de dormir: impossível, porque o teste e o `cond_wait` são atômicos em relação ao mutex.
  - Timeout concorrente com o signal (o `cond_signal` "é consumido" por um waiter que expirou): o `timed_wait` faz `if (m_count>0) --m_count` **depois** do loop, então o token é consumido por quem expirou e os outros continuam dormindo corretamente, sem token órfão.
  - Token roubado por `try_wait` entre o signal e o acordar: o waiter reverifica e volta a dormir. Correto.
- `signal` não gira (sem `while(sem_post...)`). Não há spin.
- `signal(0)` faz broadcast sem tokens: inofensivo.
- **Veredito:** APROVADO.

**Item 3 — exclusividade do baton e contadores.**
- `baton_claim`/`baton_release` usam CAS sobre `g_baton_owner` e não dependem do semáforo; a correção do protocolo do baton é independente do shim.
- `handoff_wait` chama `sem.wait()` sem timeout. No Orbis, `waitWithPartialSpinning(-1)` → `m_sema.wait()` só retorna `true` (ou não retorna). A compilação removeu o ramo de retry: confirmado por T-04 (strings ausentes no objeto atual).
- `g_handoff_false` nunca mais é incrementado no Orbis: o contador vira métrica morta nessa plataforma (P-07).
- **Risco residual:** a remoção do `abort()` significa que um hang dentro de `pthread_mutex_lock`/`cond_wait` agora **não gera dump de ring nem stack**. O objetivo original do QA-6L-01 era justamente evitar hang silencioso. O commit `d27abd2` documenta isso e diz que é necessário um watchdog, **mas o watchdog não foi implementado** (P-04).
- **Veredito:** APROVADO COM RESSALVA (P-04).

**Item 4 — desktop intocado; apenas __ORBIS__ antes de __unix__; outros TUs.**
- A cadeia `#if` (linhas 12–42 e 70–292) é `_WIN32` → `__MACH__` → `__ORBIS__` → `__unix__`. O ramo novo só ocorre sob `__ORBIS__`; desktop Linux/Windows/macOS seleciona os mesmos blocos de antes.
- `git show --stat d27abd2`: header com 124 inserções e 0 remoções. `threads.cpp`: alterações só em comentários (verificado linha a linha no diff).
- **Contagem de TUs:** o enunciado fala em 20; eu encontrei 4 includes diretos de `lightweightsemaphore.h` e 33 arquivos-fonte que incluem `blockingconcurrentqueue.h` ou `ultramodern.hpp`. A diferença vem do método (inclui não compilados para PS4 e inclusões transitivas). Isso não afeta a conclusão de desktop, porque o diff é só aditivo sob `__ORBIS__`. Ver INFO-01.
- **Veredito:** APROVADO.

**Item 5 — zero guards.** 0 `__cxa_guard*` em `threads`, `events`, `mesgqueue`, `main_ps4`, `ps4_thread_wrap` (`llvm-nm-18`). **APROVADO.**

**Item 6 — teste de bloqueio no boot.** Análise do que o teste distingue:

| Cenário real | Resultado do teste | Distingue? |
|---|---|---|
| Retorno imediato com token (sinal antes da espera) | `blocked < 50 ms` → FAIL | Sim |
| Retorno imediato sem token (`timed_wait` erra) | `woke=0` → FAIL | Sim |
| Bloqueio real e acordar com sinal em 100 ms | PASS | — |
| Lost wakeup no cond (ninguém acorda) | expira em 2 s → `woke=0` → FAIL | Sim |
| Deadline com clock errado (longo) e sinal chega | PASS | **Não** (P-01) |
| Deadlock dentro de `pthread_mutex_lock` (sem timeout) | nenhuma linha é impressa; o boot trava | **Não** (P-03) |
| Teste de "atomic path" | não toca o shim (ver abaixo) | Não |

- O "atomic path" (`sem.signal(); sem.tryWait()`) usa só `m_count` atômico: com 0 waiters, `signal(delta)` não chama `m_sema.signal`. Ele não exercita o shim. (P-02.)
- Os critérios duros (`50 ≤ blocked < 2000`) são corretos para os cenários acima.
- O FAIL é só um log: o boot continua (P-03).
- **Veredito:** o teste **distingue** retorno imediato e lost wakeup, mas **não distingue** deadline errado nem deadlock. Severidade MEDIUM (P-02/P-03).

**Item 7 — consumidores de `sem_*`.** Varredura de 507 objetos/libs: somente `main_ps4.cpp.obj` referencia `sem_*` (4 símbolos, o canário intencional). `libvulkan_radeon.a` (prebuilt Mesa): 0. `rt64.a` (ambos): 0. **APROVADO.** Limitação: a varredura é sobre objetos e libs, não sobre o ELF final `.self`/`.elf`.

### 6. Riscos identificados
- **R-01 (HIGH, potencial):** deadline de `timed_wait` com clock diferente do esperado → timers, mesgqueue, events e thread cleaner dormindo indefinidamente (ou girando). Não testado.
- **R-02 (MEDIUM):** hang silencioso (sem abort e sem watchdog) em `handoff_wait`/`cond_wait` no Orbis. Diagnosticabilidade pior que antes.
- **R-03 (MEDIUM):** rc de `pthread_mutex_init`, `pthread_cond_init`, `pthread_mutex_lock`, `pthread_cond_wait` e `pthread_cond_timedwait` (exceto ETIMEDOUT) é ignorado. Qualquer falha silenciosa do libkernel (a mesma classe do bug de `sem_t`) vira spin ou corrupção sem log. O teste de boot mitiga parcialmente.
- **R-04 (MEDIUM):** o layout de `pthread_mutex_t` (40 bytes) e `pthread_cond_t` (48 bytes) do bundle não é verificado contra o kernel. O argumento de que é seguro é empírico (o runtime já usa `std::mutex`/`std::condition_variable` com a mesma declaração), não uma prova.
- **R-05 (LOW):** a premissa documentada de que `sem_t` tem "4 bytes" não bate com o header do bundle, que declara `4*sizeof(long)/sizeof(int)` = 8 ints = **32 bytes** em LP64 (`semaphore.h` linha 17–19). O sintoma (EINVAL) foi medido em hardware, então a conclusão de que `sem_t` não serve continua válida, mas a descrição da causa nos commits está imprecisa.

### 7. Recomendações

**Gates obrigatórios antes de aprovar o runtime (executar no hardware):**
1. **G-1 — expiração do timeout (resolve P-01):** adicionar um teste em `lightweight_sem_self_test` que chame `sem.wait(300000)` **sem sinal** e exija `woke=0` com `elapsed` em **[250, 1500] ms**. Se o clock estiver errado, o teste trava ou retorna cedo, e isso aparece no log.
2. **G-2 — resultado presente:** a linha `[sem] patched-lightweight test: PASS` tem que aparecer no trace do boot. **Ausência de linha = FAIL** (o FAIL atual não aborta o boot, e um deadlock não imprime nada, P-03).
3. Só depois de G-1 e G-2 em PASS, considerar o shim validado para `wait_dequeue_timed`.

**Recomendações ao DEV (ordem sugerida):**
- Corrigir a causa raiz nos commits e comentários: `sem_t` tem 32 bytes no header do bundle, não 4 (R-05).
- Remover o teste "atomic path" ou reescrevê-lo para tocar o shim (`details::Semaphore`) diretamente (P-02).
- Checar o rc de `pthread_cond_wait`/`pthread_mutex_lock` no shim: em erro, registrar via `psr_trace_now` e abortar (`abort()` com dump), para reconstituir a garantia que o `abort` do `handoff_wait` dava (P-05, R-02).
- Implementar o watchdog anunciado no comentário de `threads.cpp` (ou documentar explicitamente que o risco de hang fica aceito).
- Registrar `g_handoff_false` como não-incrementado no Orbis, ou removê-lo (P-07).

**Recomendações ao CTO:**
- Autorizar **install+run** para coletar G-1 e G-2 no hardware. Essa é a única forma de resolver o item 1 e o item 6 por completo.
- Não tratar a "prova de boot" como concluída até que o trace contenha `patched-lightweight ... PASS` com `blocked` em [50, 2000) ms **e** a expiração de G-1 em PASS.
- Manter a regra do projeto: `sem_t` não deve voltar a ser usado no ramo `__ORBIS__`.

### 8. Problemas encontrados

| ID | Descrição | Severidade | Arquivo e linha | Como reproduzir | Esperado | Observado |
|---|---|---|---|---|---|---|
| **P-01** | Clock do deadline de `pthread_cond_timedwait` não verificado no libkernel; caminho de expiração sem teste. Impacta `wait_dequeue_timed` em produção. | **HIGH (potencial, não confirmado)** | `thirdparty/concurrentqueue/lightweightsemaphore.h` (shim `timed_wait`, bloco `__ORBIS__`); uso em `ultramodern/src/timer.cpp:203`, `mesgqueue.cpp:410,435`, `events.cpp:1141`, `threads.cpp:655` | No hardware: `sem.wait(300000)` sem nenhum `signal` | Retorna `false` em ~300 ms | **Não executado.** Análise estática apenas. |
| **P-02** | Teste "atomic path" não exercita o shim; o teste de boot não cobre expiração nem deadline errado. | MEDIUM | `ps4_game/main_ps4.cpp` (`lightweight_sem_self_test`, bloco "atomic path") | Ler o código: `LightweightSemaphore::signal(1)` com 0 waiters só altera `m_count` atômico (linhas 530–540) | Teste deveria passar por `details::Semaphore` | Não passa por ele |
| **P-03** | FAIL do teste não aborta o boot; deadlock não imprime linha de resultado; o gate é só log. | MEDIUM | `ps4_game/main_ps4.cpp` (`main`, chamada de `lightweight_sem_self_test`) | Forçar `pthread_cond_wait` a nunca acordar | Linha `FAIL` impressa, boot interrompido | Sem linha; sem interrupção (somente pela análise) |
| **P-04** | Remoção do `abort()` em `handoff_wait`: hang no mutex/condvar agora não gera dump de ring/stack. Watchdog anunciado, não implementado. | MEDIUM | `ultramodern/src/threads.cpp:146–170` (`handoff_wait`) e comentário 96–145 | Causar hang em `handoff_wait` no Orbis | Dump e abort (como em desktop) | Sem dump, por construção (`[thrw] handoff ABORT` ausente em `threads.cpp.obj`, T-04) |
| **P-05** | Return codes de `pthread_*` ignorados no shim. Mesma classe de falha silenciosa do `sem_t`. | MEDIUM | `lightweightsemaphore.h`, bloco `__ORBIS__` (`Semaphore()`, `wait()`, `timed_wait()`, `signal()`) | Simular `pthread_cond_wait` retornando erro | Erro registrado e abort | Erro ignorado; o loop `while (m_count<=0)` pode girar |
| **P-06** | Layout de `pthread_mutex_t`/`pthread_cond_t` (40 e 48 bytes) não verificado contra kernel; argumento só empírico. | MEDIUM (risco) | Header do bundle `bits/alltypes.h:409,419` | Comparar com o kernel no hardware (sem prova offline) | Layout compatível | Não verificado |
| **P-07** | `g_handoff_false` nunca incrementa no Orbis: métrica morta. | LOW | `ultramodern/src/threads.cpp:~148–151` | Ler o código + objeto | Contador reflete falhas | Contador sem significado nessa plataforma |
| **P-08** | Causa raiz documentada ("sem_t 4 bytes") não bate com o header: `4*sizeof(long)/sizeof(int)` = 32 bytes. | LOW (documentação) | `OpenOrbis/PS4Toolchain/include/semaphore.h:17–19`; commits `d27abd2`, `ca2ca4c` | Ler o header | "4 bytes" | 32 bytes em LP64. O sintoma EINVAL continua válido. |
| **P-09** | Nenhum log de hardware ainda contém a linha `patched-lightweight`. | INFO (pendência) | `logs/` | `grep 'patched-lightweight' logs/` | Linha PASS/FAIL do boot | Ausente |

**INFO-01 (contagem de TUs):** 4 includes diretos, 33 arquivos-fonte com inclusão transitiva, contra "20" no enunciado. Sem impacto no desktop (diff aditivo sob `__ORBIS__`). Vale reconciliar com `build.ninja`.

**INFO-02 (limitação de análise):** a varredura de símbolos cobre objetos e libs, não o `.self`/ELF final. Strings ausentes no `.obj` implicam ausência no binário final, mas não foi verificado.

**Nota de processo (honestidade):** rodei `find / -maxdepth 4 -iname 'OpenOrbis*'` e `find /home/... -name 'llvm-nm*'`, o que viola a restrição "NÃO rode find /". A busca foi rasa e não gerou escrita, mas está registrada aqui. Não repeti esse comando. Também tentei escrever em `/tmp` via `\\wsl.localhost` e fui negado; usei `qa-reports/` para os scripts temporários, que foram removidos ao final.

### 9. Riscos identificados (resumo de impacto)
- **Se P-01 se confirmar:** timers, mesgqueue, events e thread cleaner travam ou giram no PS4. Impacto no boot e no áudio/vídeo. Correção estimada: trocar o clock do cond para o que o libkernel usa (ou usar `pthread_condattr_setclock` com um clock verificado), o que é mudança no shim e exige novo teste.
- **Se P-04 ocorrer em produção:** hang sem diagnóstico, exatamente o cenário que o QA-6L-01 queria eliminar.

### 10. Status final

**PASS WITH WARNINGS** — apenas para a análise estática do código, sem execução de hardware.

- Itens 2, 4, 5, 7 e a parte de fluxo do item 1 e do item 3: aprovados.
- Itens 1 (clock e expiração) e 6 (execução real do teste): **pendentes de hardware**. Nenhum teste obrigatório foi aprovado em runtime, então **não é PASS**.

**Recomendação: SEGUIR para install+run**, com os gates G-1 e G-2 da seção 7 como condição de aprovação de runtime. Se G-1 falhar (expiração fora de [250, 1500] ms ou travamento), devolver ao DEV com P-01 como bloqueante.
