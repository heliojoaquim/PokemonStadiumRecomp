## QA REPORT

### 1. Identificação
- Tarefa: Auditoria independente do lote 6.L (SFO 7 núcleos + trace rico + fallback de affinity)
- Componente: port PS4 (N64ModernRuntime + ps4_game + bundle orbis-compat `make-pkg.sh`)
- Escopo: critérios 1–6 definidos pelo CTO. Somente leitura sobre produção; nenhum código alterado; nada executado no console.
- Commits auditados:
  - Principal `PokemonStadiumRecomp` branch `ps4/phase-5.3`, HEAD `0c26595` (verificado)
  - Runtime `lib/N64ModernRuntime` branch `ps4/platform-adapters`, HEAD `eab227c` (verificado)
  - Bundle `orbis-sdk-v1/orbis-compat/scripts/ps4/make-pkg.sh` (não é git; lido diretamente)
- Data da auditoria: 2026-11-30

### 2. Resumo executivo
O lote **não está aprovado**. Resultados por critério:

- **Critério 1 (SFO):** correto no código (`ATTRIBUTE=65536`, `CATEGORY=gd`, decimal = `0x10000`) e divergência documentada. Ressalvas: o parser decimal do PkgTool não foi exercitado, e não existe `param.sfo` gerado pelo script novo para inspeção. **PASS WITH WARNINGS.**
- **Critério 2 (fallback de affinity):** escotilha `PSR_THREAD_PIN=0` e isolamento do desktop estão corretos, mas **existe caminho que pede máscara vazia** (`ps4_thread_wrap.cpp:160-162`). Viola o requisito explícito. **FAIL (MEDIUM).**
- **Critério 3 (trace rico):** contadores e ring são constant-init (**zero** `__cxa_guard`/`_ZGV` nos objetos verificados, confirmado por `llvm-nm-18`). Porém a **fórmula `started-exited-1==parked_recv` está errada no caminho principal de morte** (off-by-one) e o contador **vaza** quando uma thread parada em recv é destruída. **FAIL (MEDIUM).**
- **Critério 4 (marcos T4):** monitor, timer e vi tick estão `__ORBIS__`-only, com latches constant-init e gating adequado. **PASS.**
- **Critério 5 (build):** `ninja -n` = `no work to do`; `eboot.bin` sha256 = `7af5c0123c43651c9ab5187746c70f078e80509ca9bc6c4adb283a53ad2e5eec` (confere). Build não foi refeito do zero. **PASS.**
- **Critério 6 (hipóteses):** a instrumentação atual **não diferencia** as hipóteses A e B. Há um indício forte de B (semáforo de handoff) no próprio log, e um defeito concreto no código: o retorno de `LightweightSemaphore::wait()` é ignorado nos dois pontos de handoff. **Inconclusivo; instrumentação insuficiente.**

Além disso, **nenhum log existente contém os campos novos do lote 6.L** (`created/started/exited/parked_recv`, `[ring]`). O único log do boot (`trace7`) é de um build anterior: o formato da linha `THROW` não corresponde ao código atual. Logo, **não há evidência de runtime para o lote 6.L**.

### 3. Arquivos analisados
- `orbis-sdk-v1/orbis-compat/scripts/ps4/make-pkg.sh` (linhas 266–286)
- `docs/ps4_sdk_local_patches.md` (seção 1, linhas 14–46)
- `ps4_game/ps4_thread_wrap.cpp` (280 linhas, integral)
- `ps4_game/main_ps4.cpp` (linhas 130–219, 400–415)
- `ps4_game/ps4_shims.cpp`
- `ps4_game/CMakeLists.txt` (linhas 109–116, 178–183)
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (1–489)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (integral)
- `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (25–134, 560–629)
- `lib/N64ModernRuntime/ultramodern/src/ultra_trace.cpp` (1–110, grep de `name`)
- `lib/N64ModernRuntime/ultramodern/src/events.cpp` (836–879)
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (222–251)
- `lib/N64ModernRuntime/ultramodern/src/timer.cpp` (56–67, 140–149)
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/lightweightsemaphore.h` (170–349)
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (940–999)
- `logs/console/trace7/gate_log_20261130_005311.txt` (58 linhas, integral)
- Binários: `ps4-game-build/**/threads.cpp.obj`, `mesgqueue.cpp.obj`, `scheduler_tick.cpp.obj`, `timer.cpp.obj`, `events.cpp.obj`, `ultra_trace.cpp.obj`, `ps4_thread_wrap.cpp.obj`, `main_ps4.cpp.obj`; `eboot.bin`
- `ps4_test/build/PS4_PKG/sce_sys/param.sfo` (único SFO encontrado; artefato antigo)

### 4. Testes executados

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Commits e árvore | Confirmar que o auditado é o commitado | `git log`, `git status` nos escopos | **APROVADO** (HEADs batem). Árvore principal limpa nos escopos; submódulo `N64Recomp` modificado no runtime (INFO) | `0c26595`, `eab227c` |
| T-02 | SFO: valor e tipo | `ATTRIBUTE` decimal = `0x10000`; `CATEGORY=gd` | Leitura do código de `make-pkg.sh` 279–280; decodificação de SFO com Python | **Código: APROVADO.** Artefato: **NÃO EXECUTÁVEL** (sem SFO novo; o encontrado tem ATTRIBUTE=0 e prova só que o decodificador funciona) | `make-pkg.sh:279-280`; `ps4_test/.../param.sfo` |
| T-03 | Doc de divergência | `docs/ps4_sdk_local_patches.md` registra a mudança com instrução de re-verificação | Leitura | **APROVADO** (há divergência menor de linha: doc cita ~283, real é 279) | `docs/ps4_sdk_local_patches.md:14-46` |
| T-04 | Fallback de affinity | Sem caminho de máscara vazia; escotilha `PSR_THREAD_PIN=0`; reapply correto | Análise de `thread_entry` | **REPROVADO** (máscara vazia solicitável); escotilha **APROVADA** | `ps4_thread_wrap.cpp:157-166` |
| T-05 | Isolamento do desktop | `ps4_thread_wrap` e marcos só no PS4 | `grep` em `src/` e CMake; `#if __ORBIS__` | **APROVADO** (`ps4_thread_wrap` só em `ps4_game/CMakeLists.txt:116,182-183`; zero refs em `src/`) | grep |
| T-06 | Guards nos objetos | Zero `U __cxa_guard*` e zero `_ZGV` nos TUs do escopo | `llvm-nm-18` nos 8 `.obj` | **APROVADO** (todos 0/0) | ver tabela abaixo |
| T-07 | Símbolos dos contadores | Contadores e latches em `.bss`/`.data` | `llvm-nm-18` | **APROVADO** (`b` em `g_thr_*`, `g_no_runnable_count`, `g_blocked_on_recv`, `g_first_create_traced`; `d` em `g_affinity_enabled`) | `llvm-nm-18` |
| T-08 | Fórmula de conta `started-exited-1==parked_recv` | Verificar a conta no ponto de log | Análise cruzada de `threads.cpp` (241, 319, 323) × `mesgqueue.cpp` (586–595) | **REPROVADO** (off-by-one no caminho `do_recv`; ver F-03) | `mesgqueue.cpp:591,593`; `threads.cpp:241` |
| T-09 | Vazamento do contador em destroy | `g_blocked_on_recv` volta a zero após destroy de thread parada | Análise de exceção (`thread_terminated` atravessa `do_recv`) | **REPROVADO** (vaza +1; ver F-04) | `mesgqueue.cpp:593-595`; `threads.cpp:199-205,407` |
| T-10 | Ring dump (throw e crash) | Sem alocação dinâmica; 32 entradas; buffer de pilha | Leitura de `threads.cpp:52-66,229-244`; `main_ps4.cpp:171-187,203` | **APROVADO** (buffers de pilha; `snprintf` sem malloc; `name` é NUL-terminado em `ultra_trace.cpp:146-149`). INFO: `snprintf` não é async-signal-safe (já usado no arquivo) | ver refs |
| T-11 | Marcos T4 | `__ORBIS__`-only; latches constant-init; gating | Leitura de `events.cpp:867-874`, `scheduler_tick.cpp:227-234`, `timer.cpp:59-63,143-147,183,216` | **APROVADO** (vi tick 1/s por `% 60`; monitor com `exchange`; timer com `__atomic_exchange_n`) | refs |
| T-12 | Build up-to-date | `ninja` sem trabalho pendente; hash | `ninja -n ps4_game`; `sha256sum eboot.bin` | **APROVADO** (`no work to do`; hash = `7af5c0…2eec`). Não executei build do zero | shell |
| T-13 | Evidência de runtime do lote 6.L | Existência de run com campos novos | `grep` em `logs/` por `parked_recv`, `[ring]`, `THROW NoRunnable #` | **NÃO EXECUTADO / BLOQUEADO**: zero ocorrências. Só existe `trace7` (formato antigo) | grep |
| T-14 | Catch do NoRunnable | Onde o `runtime_error` é capturado | `grep catch` em `ultramodern/src`, `librecomp`, `ps4_game`, `src/` | **INCONCLUSIVO**: único `catch(std::exception)` do PS4 é `main_ps4.cpp:406` (thread principal). Threads convidadas só capturam `thread_terminated` | `threads.cpp:297,307`; `recomp.cpp:980`; `main_ps4.cpp:406` |
| T-15 | Análise de causalidade do trace7 | A ordem de `create`/`host created`/`start` é consistente com `osCreateThread` (espera `initialized`) | Comparação linha a linha de `trace7` (25–29, 40–50) com `threads.cpp:278,290,380-383` | **REPROVADO como evidência de funcionamento**: há inversão causal no boot (antes de qualquer THROW) | `trace7:25-29,40-50` |

Guards por objeto (T-06):

| Objeto | `U __cxa_guard` | `_ZGV` |
|---|---|---|
| ultramodern `threads.cpp.obj` | 0 | 0 |
| ultramodern `mesgqueue.cpp.obj` | 0 | 0 |
| ultramodern `scheduler_tick.cpp.obj` | 0 | 0 |
| ultramodern `timer.cpp.obj` | 0 | 0 |
| ultramodern `events.cpp.obj` | 0 | 0 |
| ultramodern `ultra_trace.cpp.obj` | 0 | 0 |
| ps4_game `ps4_thread_wrap.cpp.obj` | 0 | 0 |
| ps4_game `main_ps4.cpp.obj` | 0 | 0 |

### 5. Problemas encontrados

**F-01 — HIGH — handoff ignora falha do semáforo (candidato a causa raiz de B)**
- Descrição: `LightweightSemaphore::wait()` retorna `bool`. Retorna `false` quando `sem_wait` falha com erro diferente de EINTR (`lightweightsemaphore.h:194-202`, `292`, `331`). Os dois sites de handoff descartam esse retorno: `threads.cpp:199` (`thread_context->running.wait();` em `wait_for_resumed`) e `threads.cpp:383` (`ctx->initialized.wait();` em `osCreateThread`). Com `false`, a thread segue como se tivesse recebido o baton, e duas threads convidadas podem executar ao mesmo tempo.
- Arquivo e linha: `lib/N64ModernRuntime/ultramodern/src/threads.cpp:199, 383`; `thirdparty/concurrentqueue/lightweightsemaphore.h:292, 295, 331`.
- Como reproduzir: análise de código. Não reproduzido no console. Confirmar com instrumentação (seção 6).
- Esperado: `wait()` retornando `false` deve impedir a continuação (ou ser tratado/logado).
- Observado: retorno descartado; nenhum contador ou log de `false`.
- Severidade: HIGH (se confirmado em hardware, eleva para CRITICAL: perda de exclusividade do estado do guest).

**F-02 — MEDIUM — evidência citada pelo DEV não prova execução simultânea**
- Descrição: a inversão `start id=4` antes de `host created id=4` (trace7:47 e 50) mostra que `osCreateThread` retornou antes do host sinalizar `initialized` (`threads.cpp:290` vs `:383`). Isso é indício de B (F-01), não prova de dois corpos de guest executando. Nenhuma linha do trace prova execução simultânea; o log não tem marcador de "entrou no corpo". Além disso, a inversão mais clara ocorre no boot (trace7:25–29, `create id=1 → start id=1 → entrypoint returned → host created id=1`), antes de qualquer `THROW`, então não é explicada pela hipótese A.
- Arquivo e linha: `logs/console/trace7/gate_log_20261130_005311.txt:25-29, 40-50`; `threads.cpp:290, 383`.
- Severidade: MEDIUM (conclusão não sustentada pelas evidências apresentadas).

**F-03 — MEDIUM — fórmula de conta errada no caminho principal de morte (off-by-one)**
- Descrição: o contador `g_blocked_on_recv` é incrementado em `mesgqueue.cpp:591` **antes** de `run_next_thread_and_wait` (593). Quando o throw sai por `do_recv`, a própria thread atual já está em `parked_recv`, mas `started-exited` também a inclui (ela não saiu). A fórmula `started-exited-1==parked_recv` subtrai uma segunda vez. Resultado: a mensagem mostra "discrepância" mesmo quando nada está errado. A fórmula só vale quando a thread atual **não** está em recv (caminhos `threads.cpp:319` e `:393`). Além disso, a conta só é exata em quiescência: entre o `schedule_running_thread` do emissor (`mesgqueue.cpp:562`) e o decremento do receptor (`:595`), uma thread já liberada ainda conta como parada.
- Arquivo e linha: `mesgqueue.cpp:586-595`; `threads.cpp:233-242`.
- Como reproduzir: análise de código; com o caminho `do_recv` → `run_next_thread` vazio → throw.
- Esperado: `started - exited == parked_recv` (thread atual incluída) quando todos os demais vivos estão em recv.
- Observado: fórmula impressa dá `parked_recv - 1`.
- Severidade: MEDIUM (o diagnóstico induz conclusão errada).

**F-04 — MEDIUM — contador `g_blocked_on_recv` vaza ao destruir thread parada em recv**
- Descrição: o decremento (`mesgqueue.cpp:595`) não está em RAII. Se a thread é destruída enquanto parada: `osDestroyThread` remove da fila e sinaliza (`threads.cpp:410-419`); ao acordar, `wait_for_resumed` vê contexto trocado e chama `osDestroyThread(nullptr)` → `throw thread_terminated` (`threads.cpp:204-206, 407`). A exceção atravessa `do_recv`, pulando `:595`. O `parked_recv` fica inflado em +1 por destruição.
- Arquivo e linha: `mesgqueue.cpp:593-595`; `threads.cpp:199-207, 407-419`.
- Como reproduzir: thread em `osRecvMesg` bloqueante + `osDestroyThread` de outra thread; ler `psr_guest_blocked_on_recv()` depois.
- Esperado: contador volta a 0 para essa thread.
- Observado (por análise): contador +1 permanente.
- Severidade: MEDIUM (diagnóstico: "healthy park" falso).

**F-05 — MEDIUM — fallback pode solicitar máscara vazia (violação explícita do critério 2)**
- Descrição: `real_mask` é inicializado em 0 (`ps4_thread_wrap.cpp:160`). `scePthreadGetaffinity` é declarado `void` no header do bundle, então não há como saber se falhou. Se ele não preencher a máscara, o código reaplica `0` (`:162`) sem nenhuma guarda. O código requer explicitamente que "nunca" se solicite máscara vazia; o resultado depende do kernel (EINVAL esperado, não verificado).
- Arquivo e linha: `ps4_game/ps4_thread_wrap.cpp:158-166`.
- Esperado: `if (real_mask != 0)` antes do reapply; se 0, não chamar `scePthreadSetaffinity`.
- Observado: chamada incondicional.
- Severidade: MEDIUM.

**F-06 — MEDIUM — evidência de runtime não corresponde ao código auditado**
- Descrição: `trace7` usa formato `[thr] THROW NoRunnable blocked_thread=N (every guest thread is parked)`; o `threads.cpp` atual emite `THROW NoRunnable #N ... created= started= exited= parked_recv=` (`threads.cpp:233-241`). Nenhum log do repositório contém os campos novos. Além disso, os três `THROW` de `trace7` (linhas 36, 46, 54) são seguidos de execução normal, o que não se reconcilia com o código atual: não há catch de `runtime_error` nas threads convidadas (`threads.cpp:297,307` só capturam `thread_terminated`), o que deveria chamar `std::terminate`.
- Arquivo e linha: `logs/console/trace7/gate_log_20261130_005311.txt:36,46,54,58`; `threads.cpp:233-245`.
- Severidade: MEDIUM (integridade da evidência). O DEV deve esclarecer qual binário gerou `trace7`.

**F-07 — LOW — ordem de `exited++` no fim de thread**
- Descrição: `run_next_thread` (`threads.cpp:319`) pode lançar NoRunnable antes de `g_thr_exited++` (`:323`). A thread que termina ainda não está em `exited` no momento do throw, e a fórmula dá o resultado do caminho oposto.
- Arquivo e linha: `threads.cpp:317-324`.
- Severidade: LOW.

**F-08 — LOW — fallback sem trampolim quando `malloc` falha**
- Descrição: `ps4_thread_wrap.cpp:184-192`: sem `ts`, a thread roda sem o trampolim, portanto sem o `0x7F`/fallback. A thread herda a máscara do criador (o próprio sintoma que o wrap tenta corrigir). Comportamento documentado no comentário (`:181-183`), mas sem log.
- Severidade: LOW.

**F-09 — LOW — decimal do `--value` do PkgTool não exercitado**
- Descrição: o próprio comentário admite que o parser de `Integer` é indocumentado (`make-pkg.sh:275-277`). Não existe `param.sfo` gerado pelo script novo para inspecionar. O único SFO encontrado (`ps4_test/build/PS4_PKG/sce_sys/param.sfo`) tem ATTRIBUTE=0 (anterior à correção).
- Arquivo e linha: `make-pkg.sh:279`.
- Como verificar: após o próximo `make-pkg`, decodificar `sce_sys/param.sfo` e confirmar `ATTRIBUTE == 0x10000` (script de decodificação usado aqui: `qa-reports/tmp_sfo6L.py`).
- Severidade: LOW (verificação pendente).

**F-10 — LOW — divergência de número de linha na doc**
- Descrição: `docs/ps4_sdk_local_patches.md:18` cita "~linha 283"; o `sfo_set ATTRIBUTE` está na linha 279 de `make-pkg.sh`.
- Severidade: LOW.

**F-11 — INFO — `signal()` gira indefinidamente se `sem_post` falhar**
- Descrição: `lightweightsemaphore.h:245,252` (`while (sem_post(...) == -1);`). Erro de `sem_post` vira travamento, não dessincronização. Não é a causa observada, mas é um risco no mesmo primitivo.
- Severidade: INFO.

**F-12 — INFO — árvore de trabalho suja**
- Descrição: `lib/N64ModernRuntime` com `m N64Recomp` (submódulo modificado); principal com `M _listen_klog.ps1`, `m disasm`, arquivos não rastreados em `logs/` e `" em"`. Fora do escopo, mas afeta reprodutibilidade do pacote.
- Severidade: INFO.

**Verificação do critério 3 — ring dump e crash handler:** aprovados (buffers de pilha, sem `malloc`, 32 entradas nos dois caminhos). Ressalva INFO em F-11 para o uso de `snprintf` no handler.

### 6. Riscos identificados

**Análise do critério 6 — hipótese A (throws concorrentes na janela de morte) × hipótese B (LightweightSemaphore perde exclusividade fora da janela de morte):**

Evidência a favor de B, já presente no log:
1. A inversão causal no boot (`trace7:25-29`) ocorre **antes do primeiro THROW** (linha 36). A hipótese A não pode produzi-la.
2. O mecanismo para essa inversão existe no código: `osCreateThread` retorna antes do host sinalizar se `initialized.wait()` retornar `false` sem sinal (F-01). Isso é exatamente o que o log mostra.
3. A exclusividade do handoff não depende de afinidade. Mesmo com ou sem `0x7F`, duas threads só executam ao mesmo tempo se o baton estiver quebrado. Portanto a afinidade não explica o evento e não deve ser tratada como causa.

Evidência a favor de A: os `THROW` ocorrem no mesmo intervalo da morte; mas não há prova de concorrência nesse intervalo (F-02).

**Próximo run e o que o diferencia:**
- Sob **B**: `wait()` retornando `false` (com `errno`) é observado pelo menos uma vez, **inclusive no boot**; e/ou uma detecção de "dois donos" dispara **antes** do primeiro THROW.
- Sob **A**: `wait()` nunca retorna `false`; detecção de "dois donos" aparece **apenas** perto de THROW; a ordem create/host/start é sempre causal.

**A instrumentação atual é insuficiente.** Falta:
1. Capturar o retorno de `wait()` em `threads.cpp:199` e `:383` e registrar contagem e `errno` quando `false` (o `errno` deve ser lido imediatamente após o retorno).
2. Um detector direto de exclusividade: um dono global atômico. Definir ao entrar no corpo do guest (após `wait_for_resumed` retornar `true`) e limpar no handoff (`run_next_thread`, antes do `signal`). Logar `CONCURRENT owner=X new=Y` com timestamp se a entrada encontrar outro dono. Esse é o único teste direto da invariante, e independe de morte.
3. Um marcador de "entrou no corpo" (hoje `[Thread] Thread started` é `debug_printf`, não aparece no log do console).
4. Corrigir F-03 e F-04 antes de qualquer conclusão baseada nas contas.

Riscos técnicos:
- Risco de **exclusividade quebrada** (F-01): corrupção silenciosa de estado do guest, potencialmente CRITICAL.
- Risco de **diagnóstico enganoso** (F-03, F-04, F-06): conclusões erradas sobre o motivo da morte.
- Risco de **afinidade vazia** (F-05): depende do kernel; pode bloquear a thread.
- Risco de **validação incompleta do SFO** (F-09): se o PkgTool interpretar o decimal de forma diferente, o `0x7F` continua falhando sem sinal claro (o fallback mascararia o problema).

### 7. Recomendações

Para o DEV (antes do próximo run no console):
1. **F-01:** tratar o retorno de `wait()` em `threads.cpp:199` e `:383`. No mínimo, logar `false` + `errno` e contar; idealmente, não prosseguir sem o handoff.
2. **F-03:** ajustar a fórmula: `started - exited == parked_recv` quando a thread atual é recv-parked; `started - exited - 1 == parked_recv` nos caminhos `:319`/`:393`. Ou logar as duas fórmulas separadamente.
3. **F-04:** tornar o decremento de `g_blocked_on_recv` à prova de exceção (RAII, ou try/catch que decrementa e relança).
4. **F-05:** guarda `if (real_mask != 0)` antes de reaplicar; se `0`, não chamar `scePthreadSetaffinity`.
5. Adicionar o detector de exclusividade (dono global, seção 6) e o marcador de "entrou no corpo".
6. **F-06:** esclarecer qual binário gerou `trace7`; anexar o hash do eboot a cada log.
7. **F-09:** após o próximo `make-pkg`, decodificar o `param.sfo` e confirmar `ATTRIBUTE=0x10000`.
8. **F-10:** corrigir a linha citada na doc.
9. **F-07:** mover `exited++` para antes de `run_next_thread` no caminho de término, ou documentar a diferença.

Para o CTO:
1. Não instalar o pacote atual como "validação" do lote 6.L: o único run disponível não exercita a instrumentação nova, e a instrumentação atual não distingue A de B.
2. Autorizar o retorno ao DEV para as correções acima. O item de SFO (critério 1) é independente e pode ser testado no mesmo ciclo.
3. Tratar F-01 como investigação prioritária: se confirmado, o problema é de correção do handoff, não de afinidade nem de throws.
4. Exigir que a evidência do próximo run venha do binário com hash declarado (o trace atual não permite isso).

### 8. Status final

**FAIL**

Justificativa: critérios 2 e 3 não atendidos (F-03, F-04, F-05), e o critério 6 é inconclusivo porque a instrumentação atual não diferencia as hipóteses, com defeito concreto no código de handoff (F-01). Critérios 1, 4 e 5 aprovados (com ressalvas). Nenhum run com o lote 6.L foi feito; a validação do SFO em hardware continua **pendente** (sem ela, o critério 1 não é comprovado de ponta a ponta).

**Recomendação: DEVOLVER ao DEV.** Não instalar para teste de diagnóstico: o próximo run não pode discriminar A de B com a instrumentação atual. Após as correções F-01, F-03, F-04, F-05 e o detector de exclusividade, reauditar e então instalar/testar.

Arquivos temporários desta auditoria (dentro de `qa-reports/`, permitido): `tmp_audit6L.sh`, `tmp_sfo6L.py`.
