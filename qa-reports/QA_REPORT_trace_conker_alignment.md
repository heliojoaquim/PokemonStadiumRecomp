# QA REPORT

### 1. Identificação
- **Tarefa:** Auditoria independente do lote trace channel + alinhamento Conker-PS4 (port PS4, FW 13.50 + GoldHEN).
- **Componente:** `ultramodern/include/ultramodern/ps4_trace.hpp`, `librecomp/src/recomp.cpp` (blocos `__ORBIS__`), `ultramodern/src/threads.cpp` (bloco PS4), `ps4_game/ps4_thread_wrap.cpp`, `ps4_game/CMakeLists.txt`.
- **Commits auditados:**
  - Runtime `lib/N64ModernRuntime` (branch `ps4/platform-adapters`): `40c5aa9` (trace per-line open+write+close), `7ca96af` (prioridades via `scePthreadSetprio`).
  - Principal (branch `ps4/phase-5.3`): `fae897a` (wraps `pthread_create`/`pthread_once`, afinidade, piso de stack).
  - Contexto já auditado pelo CTO: `cdf13be`, `dcf56e4`, `37b834e`.
- **Escopo:** leitura de código, análise de binário (ELF/objdump), compilação dos TUs alterados com as flags reais do ninja, testes de comportamento no host (glibc, ASan/UBSan) e teste do canal de trace. **Nenhum código de produção foi modificado. Nada foi executado no console.**
- **Data da auditoria:** 2026-11-29.

### 2. Resumo executivo
O lote está **correto no que se propõe a fazer**, e os critérios 1 a 8 foram avaliados. O `eboot.bin` corresponde ao hash declarado (`bcfdccfe…dd273d4`) e o build incremental está atualizado (`ninja: no work to do`). No binário, não há nenhuma referência `U __cxa_guard*` nos TUs do escopo, `pthread_create`/`pthread_once` internos resolvem para os wraps, e `__real_pthread_create` cai no interposer do orbis-compat sem recursão. Os 20 testes de comportamento do wrapper (pin ligado, pin desligado, ASan/UBSan e falha de `malloc`) passaram. O canal de trace preserva o orçamento de 8000 linhas e o `psr_trace_now` ilimitado.

Não há **BLOCKER**. Há **2 MAJOR** que devem ser acompanhados junto com o teste de hardware (não impedem o teste):
1. O risco de guard-abort **não foi eliminado do binário como um todo** (220 variáveis `_ZGV`, ~40 TUs). O lote cumpre o critério apenas no escopo auditado.
2. A afinidade `0x7F` depende de um bit do `param.sfo` (7 cores) que **não pode ser verificado neste repositório**, e o retorno de sucesso de `scePthreadSetaffinity` não é registrado.

Demais itens são MINOR/OBSERVATION. A ressalva de conflito de evidências do `pthread_once` (critério 7) é **segura nos dois cenários**.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (108 linhas)
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (bloco PS4, linhas ~101–145; chamadas em 243)
- `lib/N64ModernRuntime/ultramodern/src/timer.cpp` (135), `ultramodern/src/events.cpp` (837, 1038, 1102)
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (blocos `__ORBIS__` 913–984)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ultramodern.hpp` (enum `ThreadPriority` linha 175; `debug_printf` linha 263)
- `ps4_game/ps4_thread_wrap.cpp` (267 linhas; `psr_scePthreadSetaffinity` 68, `kStackFloor` 83, `affinity`/`thread_entry` ~95–156, `__wrap_pthread_create` ~158–229, `__wrap_pthread_once` 232–267)
- `ps4_game/CMakeLists.txt` (113–116 fonte; 177–195 `target_link_libraries` com `--wrap`)
- SDK: `orbis-sdk-v1/sdk/include/orbis/libkernel.h` (486, 559, 635, 671, 683), `orbis-sdk-v1/sdk/include/bits/alltypes.h` (311), `orbis-sdk-v1/sdk/include/orbis/_types/pthread.h` (24–26)
- orbis-compat: `src/orbis_thread.cpp` (interposer `pthread_create`, ~365–420), `include/bits/alltypes.h` (comentário pthread_once), `README.md` §2.1 (linhas 167–192), `include/sys/umtx.h` (91, 207, 216, 373)
- Docs: `docs/PS4_GTA4_TO_STADIUM_COMPARISON.md` (112–118, 147), `docs/PS4_GTA4_REFERENCE_AUDIT.md` (274–278)
- Pacotes: `ps4_test/package.sh` (48), `ps4_test/graphics_smoke/package.sh` (40), `ps4_test/ps4_vulkan_triangle/scripts/repkg_gnm.sh` (42), `ps4_test/build/PS4_PKG/sce_sys/param.sfo` (decodificado)
- Binário/artefatos: `ps4-game-build/eboot.bin`, `ps4-game-build/ps4_game` (ELF), `CMakeFiles/ps4_game.dir/ps4_thread_wrap.cpp.obj`, `ultramodern/.../threads.cpp.obj`, `ultramodern/.../events.cpp.obj`, `librecomp/.../recomp.cpp.obj` e todos os demais `*.obj` (varredura)

### 4. Testes executados

| ID | Nome | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Hash do eboot | Confirmar o artefato declarado | `sha256sum ps4-game-build/eboot.bin` | **APROVADO** | `bcfdccfe4ad268265fed7342e42ef997327363ca4f5697b3163a4ede2dd273d4` (igual ao declarado). ELF `ps4_game`: `8c5169f0…4b04` |
| T-02 | Build incremental | Build do alvo `ps4_game` | `ninja -n -C ps4-game-build ps4_game` | **APROVADO (incremental)** | `ninja: no work to do`. Build *from-scratch* **não executado** (ver §5 OBS-10) |
| T-03 | Warnings dos TUs alterados | Compilar com as flags reais do ninja + `-Wall -Wextra` | `ninja -t commands` → recompilação em `qa-reports/tmp_build` | **APROVADO** | `ps4_thread_wrap.cpp`: 0 warnings. `threads.cpp`: 0. `recomp.cpp`: 1 warning **pré-existente** (macro `UNUSED` redefinida em third-party rabbitizer, fora do diff) |
| T-04 | Guard em TUs do escopo | Critério 1 (fonte + binário) | `llvm-nm-18 <obj> \| grep ' U __cxa_guard'` e `_ZGV` nos `.obj` de `ps4_thread_wrap`, `threads`, `events`, `recomp` | **APROVADO (escopo)** | 0 referências `U __cxa_guard*` nesses 4 TUs. `ps4_trace::budget` é `d` (dados, inicialização constante) sem `_ZGV`. Ver P-01 (fora do escopo) |
| T-05 | Guard no ELF final | Critério 1 / 6 | `llvm-nm-18 ps4_game \| grep ' U __cxa_guard'` | **APROVADO** | 0 `U`. Só as definições `T __cxa_guard_*` da libc++abi embutida (não contam) |
| T-06 | Wraps no binário | Critério 6 | `llvm-nm-18 ps4_game`; `objdump -d` (call sites) | **APROVADO** | `__wrap_pthread_create` (0xb830) chamado 24×; `__wrap_pthread_once` (0xbb00) chamado 6×; 0 chamadas diretas a `pthread_once`; 0 `call pthread_create@plt`; `pthread_create` (0x8f90) = interposer orbis-compat |
| T-07 | `__real_pthread_create` | Critério 6 | Disassembly de `__wrap_pthread_create` | **APROVADO** | Duas chamadas `call 8f90 <pthread_create>` (caminho com e sem cópia de attr). Interposer (`0x8f90`) chama `scePthreadCreate`, **não** chama o wrap (sem recursão) |
| T-08 | Interposer e recursão | Critério 2 | Call targets de `pthread_create` (orbis) | **APROVADO** | Sem `call __wrap_pthread_create` dentro do interposer |
| T-09 | Símbolos SDK | Critério 4/6 | `llvm-nm-18 ps4_game` | **APROVADO** | `scePthreadSetaffinity`, `scePthreadGetaffinity`, `scePthreadSetprio` como `U` (importados) |
| T-10 | Wrapper: comportamento (pin ligado) | Critérios 2, 3 | `qa-reports/tmp_build/host/wrap_test.cpp` (inclui `ps4_thread_wrap.cpp` **verbatim**), glibc, `-Wl,--wrap=pthread_create -Wl,--wrap=pthread_once`, stubs de `scePthread*` | **APROVADO 20/20** | T1a–f (retorno preservado, afinidade 0x7F na thread nova), T2a–e (64K+DETACHED → piso 2 MiB na cópia, attr do chamador intacta), T3 (4 MiB honrado), T4 (guardsize), T5 (rc≠0 propagado), T6 (criação aninhada, sem deadlock), T7a/b (`pthread_once` 8-way: init 1×, todos esperam), T8a/b (exceção propagada), T9 (init lança sob contenção, waiters liberados) |
| T-11 | Wrapper: `PSR_THREAD_PIN=0` | Critério 5 (escape hatch) | Mesmo binário com a variável | **APROVADO** | `affinity calls total=0`; T1d confirma não aplicado |
| T-12 | Wrapper: ASan + UBSan + LSan | Critérios 2 (destroy/free em todos os caminhos) | Build B (`-fsanitize=address,undefined`) | **APROVADO** | Todos os 20 testes PASS, sem diagnóstico de sanitizer (nota: o exit code foi perdido pelo `tail`; a ausência de report é a evidência) |
| T-13 | Wrapper: falha de `malloc` do ThreadStart | Critério 2 (sucesso e falha de malloc) | Build C com `-Wl,--wrap=malloc` forçando NULL no `malloc(16)` | **APROVADO 3/3** | T11a: `pthread_create` rc=0; T11b: start roda e retorna 7; T11c: sem trampolim → afinidade não aplicada (degradação documentada) |
| T-14 | Canal de trace: limites e NUL | Critério 8 | `ps4_trace.hpp` copiado com caminho redirecionado; `trace_test.cpp` (comprimentos 237/238/239/300 e 509/510/511/600; 8100 chamadas de `psr_trace`) | **REPROVADO no detalhe (MINOR)** | 8005 linhas, todas terminadas em `\n`; orçamento correto (8000 `psr_trace` + `psr_trace_now` ilimitado). **6 linhas** com byte NUL antes do `\n` (índices 237 e 509). Ver P-03 |
| T-15 | Desktop: no-op | Critério 5 | `g++ -fsyntax-only` de `ps4_trace.hpp` sem `__ORBIS__` | **APROVADO** | Compila com `-Wall -Wextra`, sem warnings |
| T-16 | Priorização: mapeamento | Critério 4 | Leitura de `threads.cpp:122–130` | **APROVADO** | Low=720, Normal=700, High=660, VeryHigh=640, Critical=620 (exatamente o especificado) |
| T-17 | Priorização: chamador | Critério 4 | Grep de `set_native_thread_priority` | **APROVADO** | Todos os chamadores rodam dentro da própria thread (`threads.cpp:243`, `timer.cpp:135`, `events.cpp:837/1038/1102`); `pthread_self()` correto |
| T-18 | Assinatura da afinidade | Critério 6 | Comparação com `scePthreadAttrSetaffinity(attr, uint64_t)` (`libkernel.h:486`) e doc GTA4 (`scePthreadSetaffinity(thread, 1 << core)`) | **INCONCLUSIVO (ABI)** | Convenção por valor é consistente com o SDK e o doc, mas **não há medição em hardware** da assinatura real. Ver P-02 |
| T-19 | Precondição 7 cores | Critério 6/7 | Decodificação de SFO (`qa-reports/qa_sfo.py`) e grep de `ATTRIBUTE` | **NÃO VERIFICÁVEL** | O único `param.sfo` do repo é de um pacote de exemplo (`BREW00083`, `ATTRIBUTE=0x0`). Não há `param.sfo` do Pokémon Stadium. Ver P-02 |
| T-20 | Verificações não executadas | — | — | **NÃO EXECUTADO** | Build *from-scratch* em diretório separado; teste em console (orquestração do CTO); validação de guards em runtime |

#### Veredicto por critério

| # | Critério | Veredicto | Observação |
|---|---|---|---|
| 1 | Zero risco de guard-abort (escopo) | **PASS** | Escopo limpo (T-04/T-05). Risco residual fora do escopo: **P-01** |
| 2 | Wrap `pthread_create` | **PASS** | `__real_pthread_create` em todos os caminhos (`ps4_thread_wrap.cpp:215`, única chamada cobre malloc OK e malloc NULL); `detachstate`/`guardsize` copiados (T2, T4); `pthread_attr_destroy(&raised)` em `:222`, executado após o create, sem `return` entre init e destroy; `free(ts)` em `:224` só quando rc≠0; sem locks (sem deadlock, T6); `return start(arg)` em `:155` preserva retorno (T1b). Ressalva: **P-06** |
| 3 | Wrap `pthread_once` | **PASS** | `static_assert` em `:236` compila (4 bytes). Flag `DONE` gravado por destrutor (`MarkDone`), então exceção não deixa "preso em 1" (T9). Espera com `sched_yield` termina quando DONE é gravado (abort mata o processo). Ressalva de semântica: **P-04** |
| 4 | Prioridades | **PASS WITH WARNINGS** | Mapeamento exato; `pthread_self()` correto; desktop intocado. `rc` é logado **só na primeira chamada**; falhas posteriores são descartadas (**P-05**) |
| 5 | Desktop intocado | **PASS** | `ps4_trace.hpp:103–104` no-op; wraps só no target `ps4_game` (`CMakeLists.txt:182–183`, ambos em `target_link_libraries(ps4_game PRIVATE …)`); branches desktop de `threads.cpp` sem diff |
| 6 | Build PS4 e binário | **PASS WITH WARNINGS** | Hash OK; build atualizado; wraps verificados no binário; `__real_` resolve corretamente. Build *from-scratch* **não** executado. Afinidade/ABI e precondição de 7 cores: P-02 |
| 7 | Conflito de evidências do `pthread_once` | **PASS** | Seguro nos dois cenários (ver §6, R-02) |
| 8 | Canal de trace | **PASS WITH WARNINGS** | `emit` sem `static` (`ps4_trace.hpp:47–54`); `budget` constant-init (`:30`); `psr_trace_now` ilimitado com buffer 512 (`:85`). Ressalvas: **P-03** (NUL), **P-07** (orçamento não-atômico na admissão) |

### 5. Problemas encontrados

Classificação pedida: BLOCKER / MAJOR / MINOR / OBSERVATION (equivalência com o padrão CRITICAL/HIGH/MEDIUM/LOW/INFO: BLOCKER≈CRITICAL, MAJOR≈HIGH, MINOR≈MEDIUM/LOW, OBSERVATION≈INFO).

**Nenhum BLOCKER.**

---

**P-01 — MAJOR — Classe guard-abort continua presente em outros TUs do binário**
- **Descrição:** o commit `40c5aa9` elimina o guard apenas no caminho de trace/threads. O binário ainda contém **220** símbolos `_ZGV*` (variáveis de guarda de static local) e referências `U __cxa_guard_acquire/release` em ~40 TUs, entre eles:
  - `librecomp/src/pi.cpp.obj` → `do_dma` (`s_pi_debug`, caminho de DMA)
  - `librecomp/src/rsp.cpp.obj` → `run_task` (`s_dispatch_check`, RSP)
  - `librecomp/src/si_joybus.cpp.obj` (`joybus_trace`), `mods.cpp.obj` (`scan_mod_folder`), `overlays.cpp.obj` (~20 guardas), `gbpak.cpp.obj`, `audio_uaf_protect.cpp.obj`, `mod_manifest.cpp.obj`
  - `ultramodern/.../platform/ps4/filesystem.cpp.obj` (3), `ultramodern/.../audio.cpp.obj` (2)
  - `rt64/…` (texture_cache, present_queue, workload_queue, rsp, rdp, rdp_tmem, etc.)
- **Arquivo/linha:** ver objetos listados; fonte, ex.: `librecomp/src/rsp.cpp` (`recomp::rsp::run_task`), `librecomp/src/pi.cpp` (`do_dma`).
- **Como reproduzir:** `llvm-nm-18 <obj> | grep ' U __cxa_guard'` em `ps4-game-build`.
- **Esperado:** nenhuma guarda de static local com init dinâmico alcançável a partir de thread recém-criada.
- **Observado:** guardas presentes. Se algum desses caminhos rodar pela primeira vez numa thread nova (RSP, DMA, joybus), o mesmo SIGABRT do boot test #6 pode reaparecer. A auditoria não provou se esses caminhos são alcançados antes do crash atual.

**P-02 — MAJOR — Afinidade `0x7F` depende de precondição não verificada; sucesso não é observado**
- **Descrição:**
  1. O doc do próprio projeto afirma que **7 cores exigem o bit `0x00010000` em `param.sfo` ATTRIBUTE**; sem ele, o default é **6 cores** (`docs/PS4_GTA4_TO_STADIUM_COMPARISON.md:112,118,147`; `docs/PS4_GTA4_REFERENCE_AUDIT.md:278`). A mesma doc classifica Pokémon Stadium como "6 (default)" (linha 112).
  2. Busca em todo o sistema de arquivos (`find / -iname param.sfo`, concluída em segundo plano) encontrou apenas 3 SFOs: o pacote de exemplo do repo (`ps4_test/build/PS4_PKG`), um template e um sample do OpenOrbis. **Nenhum `param.sfo` do Pokémon Stadium existe nesta máquina.** Os pacotes de teste do repo gravam `ATTRIBUTE=0` (`ps4_test/package.sh:48`, `graphics_smoke/package.sh:40`, `repkg_gnm.sh:42`). O `param.sfo` decodificado (`ps4_test/build/PS4_PKG/sce_sys/param.sfo`) tem `ATTRIBUTE=0x0`. **Não há `param.sfo` do Pokémon Stadium** no repositório; o handoff citado (`HANDOFF-2026-11-02.md`) não está aqui.
  3. `thread_entry` (`ps4_thread_wrap.cpp:149–152`) só registra **falha** de `scePthreadSetaffinity`, e via `psr_trace` (orçamento limitado). Sucesso não é registrado.
  4. A ABI real `scePthreadSetaffinity` é declarada como `void f()` no header (`libkernel.h:671`). O wrapper assume `(pthread_t, uint64_t)` por valor. A convenção é consistente com `scePthreadAttrSetaffinity(attr, uint64_t)` (`libkernel.h:486`) e com o doc GTA4, mas não há medição.
- **Impacto:** se o pacote não tiver o bit, `0x7F` pode ser rejeitado (a correção vira no-op silencioso) ou aceito com cores indisponíveis. Em ambos os casos a hipótese do fix fica sem validação, e o hardware não diz o motivo.
- **Como reproduzir:** `grep -rn "ATTRIBUTE" ps4_test docs`; decodificar o SFO com `qa-reports/qa_sfo.py`.
- **Esperado:** `param.sfo` do jogo com ATTRIBUTE compatível com a máscara usada, e rc de sucesso/falha visível no log do primeiro trampolim.
- **Observado:** precondição não verificável neste repo; log de sucesso ausente.

**P-03 — MINOR — Linhas truncadas do trace contêm byte NUL antes do `\n`**
- **Descrição:** `vsnprintf(buf, sizeof(buf)-2, …)` grava no máximo `sizeof-3` caracteres + NUL. Quando a mensagem atinge o limite, o código só trunca quando `n >= sizeof(buf)-1` (`ps4_trace.hpp:73–74` e `:93–94`), então, para `n == sizeof(buf)-2`, o NUL do `vsnprintf` permanece dentro da linha emitida (`emit(buf, n+1)`). Para mensagens maiores, o mesmo ocorre.
- **Arquivo/linha:** `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp:73–77` (psr_trace, buf 240) e `:93–97` (psr_trace_now, buf 512).
- **Como reproduzir:** `qa-reports/tmp_build/host/trace_test.cpp` (comprimentos 238 e 510 ou mais).
- **Esperado:** linhas de texto puro, truncadas no comprimento máximo, sem NUL.
- **Observado:** 6 linhas com NUL em 237/509 (ex.: `…aaaaa\x00\n`). O log fica "binário" para `grep`.

**P-04 — MINOR — `pthread_once` marca DONE após init que lança exceção (diverge do POSIX)**
- **Descrição:** `MarkDone` (`ps4_thread_wrap.cpp` em `__wrap_pthread_once`) grava `DONE` na saída do escopo inclusive por exceção. Os chamadores seguintes passam sem reexecutar init e sem erro. No POSIX, o once volta a "não executado" quando init é cancelado.
- **Como reproduzir:** `qa-reports/tmp_build/host/wrap_test.cpp`, teste T8b (build A): a 2ª chamada retorna 0 e `g_throw_runs` permanece 1.
- **Esperado (POSIX):** nova tentativa, ou erro explícito.
- **Observado:** falha de init é engolida silenciosamente; usuários seguintes operam com estado não inicializado. Hoje os usuários conhecidos (`sys/umtx.h`, libc++) não lançam, então o risco é baixo.

**P-05 — MINOR — Falhas de `scePthreadSetprio` após a primeira chamada são descartadas**
- **Descrição:** a mensagem usa `debug_printf(...)` (`threads.cpp:143`), e `debug_printf` é **macro vazia em todas as plataformas** (`ultramodern.hpp:263`). O commit diz "rc logado", mas só a primeira chamada registra (via `psr_trace`, `threads.cpp:139–140`).
- **Esperado:** falhas registradas no canal que entrega no console (`psr_trace`/`psr_trace_now`).
- **Observado:** falhas silenciosas. Afeta a capacidade de diagnóstico no hardware.

**P-06 — MINOR — Cópia de attr no piso de stack descarta os demais atributos**
- **Descrição:** ao elevar o piso, `__wrap_pthread_create` copia apenas `detachstate` e `guardsize` (`ps4_thread_wrap.cpp:200–208`). `schedpolicy`, `inheritsched`, `scope` e `schedparam` do attr do chamador são descartados sem aviso, e o comentário ("Carrega o que o chamador ESCOLHEU") declara o contrário.
- **Impacto:** hoje não observado (chamadores conhecidos passam `NULL` ou só stack, não verificado para Mesa/RADV). Se algum chamador usar `PTHREAD_EXPLICIT_SCHED`, a diferença é silenciosa.

**P-07 — OBSERVATION — Admissão do orçamento não é atômica**
- **Descrição:** `psr_trace` faz `load() <= 0` (`ps4_trace.hpp:61`) e depois `fetch_sub` (`:64`). Threads concorrentes podem passar juntas, e o orçamento estoura no máximo em N (número de threads que chamam em simultâneo). Não é problema de correção.

**P-08 — OBSERVATION — Cada `pthread_create` passa por duas camadas**
- **Descrição:** o wrap aloca `ThreadStart` e o interposer do orbis-compat aloca o próprio `StartArg` e cria um `pthread_attr_t` extra. Isso é dois `malloc`, dois trampolins e dois `init/destroy` de attr por thread. O orbis-compat README indica que o pool de attrs é o que esgota primeiro. **Não medido aqui.** Vale comparar contagem de threads e pool no console.

**P-09 — OBSERVATION — Mudança de comportamento de prioridade (validar no hardware)**
- **Descrição:** o mapeamento muda o escalonamento real: threads de jogo passam de 700 para **660** (`threads.cpp:243`, High), o timer vai para **640** (`timer.cpp:135`), a VI para **620** (`events.cpp:837`), e a SP task fica em 700 (`events.cpp:1038/1102`). Threads de alta prioridade podem starvar threads de 700 (main, RADV/WSI) e gerar inversão de prioridade com mutexes. Não há evidência local de efeito.

**P-10 — OBSERVATION — Limites da verificação e higiene do workspace**
- Build *from-scratch* não executado; a verificação de build é incremental (`no work to do`) mais recompilação isolada dos TUs alterados em `qa-reports/tmp_build`.
- Artefato grande deixado pela auditoria: `qa-reports/tmp_build/psr_disasm.txt` (disassembly completo, ~23 milhões de linhas). **Deve ser removido** (o shell estava indisponível no momento do fechamento). `psr_boot_trace` de host também pode ser apagado.
- Submódulo `lib/N64ModernRuntime/N64Recomp` está "modified" (`m`) e a principal tem muitos arquivos não rastreados em `logs/` e `_*.ps1`. Não pertencem aos commits auditados.

### 6. Riscos identificados

- **R-01 (guard-abort fora do escopo — P-01):** o diagnóstico do boot test #6 aponta para um libc++abi cujo guard aborta em thread recém-criada. A correção foi aplicada só ao trace. Qualquer TU da lista de P-01 que executar pela primeira vez numa thread nova reproduz o mesmo SIGABRT, com impacto alto (processo morre no boot) e probabilidade desconhecida.
- **R-02 (conflito `pthread_once` — critério 7):** há duas medições: Conker (kernel escreve 16 bytes) e orbis-compat README §2.1 (hardware escreveu 1 byte; `ORBIS_PTHREAD_ONCE_INIT` é `{0, NULL}`, `NEEDS_INIT=0`). **O wrap é seguro nos dois cenários**, por três motivos verificados:
  1. Escreve apenas 4 bytes, dentro do `int` de 4 bytes do header (`static_assert`); não chama o kernel, então o layout medido pelo kernel não importa.
  2. `PTHREAD_ONCE_INIT` (`0`) e `ORBIS_PTHREAD_ONCE_INIT` (primeiro int = 0) são compatíveis com o estado "never" do wrap.
  3. Todos os `pthread_once` do link são resolvidos para o wrap (0 chamadas diretas), e o único uso no repo (`sys/umtx.h`) vai pelo link. **Risco residual teórico:** se uma `pthread_once_t` for inicializada por código de sistema (`libkernel.so`) e compartilhada com o nosso código, o estado DONE do kernel (possivelmente 1) seria lido como "running", e a espera ficaria presa. Nenhum caso assim foi encontrado.
- **R-03 (afinidade — P-02):** hipótese central do fix (`0x7F`) não foi validada no console, e o pacote real do jogo não está no repositório.
- **R-04 (perda silenciosa de diagnóstico — P-05, P-03):** falhas de prioridade após a primeira chamada e linhas com NUL dificultam a leitura do log que o CTO usará no hardware.
- **R-05 (prioridade — P-09):** risco de starvation/inversão, não reproduzido aqui.

### 7. Recomendações

**Para o CTO (decisão de processo):**
1. **Seguir para teste em hardware** com o lote atual. Não há BLOCKER. Antes ou durante o teste, confirmar as duas precondições:
   - a. **Afinidade:** verificar o bit `0x00010000` no `param.sfo` do pacote do jogo (o SFO do Pokémon Stadium não está no repo). Se o bit não estiver presente, a máscara deve ser ajustada à lista de cores disponíveis, uma decisão do CTO com base em medição.
   - b. **Observabilidade:** confirmar que o log do primeiro trampolim registra o rc de sucesso de `scePthreadSetaffinity` (hoje só falha é registrada), para validar a ABI (P-02).
   - c. **Guards (P-01):** antes do teste, listar os guards dos TUs de `rsp.cpp`, `pi.cpp`, `si_joybus.cpp`, `mods.cpp`, `overlays.cpp` e decidir se são alcançados em thread nova. A linha `[boot]` mais recente em `/data/psr_boot_trace.log` identifica o passo que morreu.
2. Não devolver ao DEV por causa dos MINOR. Corrigir P-03, P-04, P-05 e P-06 no próximo lote.

**Para o DEV (próximo lote, sem prazo imediato):**
- P-03: no `psr_trace`/`psr_trace_now`, quando truncar, usar o último índice válido (`n = sizeof(buf)-3` antes de gravar `\n`), e garantir que nenhum NUL entre na linha.
- P-04: decidir o contrato: (a) re-armar o once em caso de exceção (volta a 0 e notifica), ou (b) documentar e propagar. O comentário do wrap deve refletir a escolha.
- P-05: trocar `debug_printf` por `psr_trace`/`psr_trace_now` nas falhas de `scePthreadSetprio`.
- P-06: copiar todos os atributos relevantes (`schedpolicy`, `inheritsched`, `scope`, `schedparam`) ou corrigir o comentário e registrar a limitação.
- P-07: admissão do orçamento via `fetch_sub` com checagem do valor anterior (CAS), se exatidão for necessária.
- P-01: converter os guards alcançáveis por threads para constant-init ou remover o static local; ou registrar o risco como aceito explicitamente.
- Adicionar um teste de regressão de host como o `wrap_test.cpp` ao repositório (sob `qa-reports/` ou `tests/`), já que cobre 20 critérios.

**Para o QA (próxima auditoria):**
- Build *from-scratch* em diretório separado (`/tmp/ps4-build-clean`) para cumprir o critério 6 literalmente.
- Após o teste de hardware: comparar `[thr] prio map first call` e `[thrw] first create` com os logs, e medir pool de attr e contagem de threads (P-08).

### 8. Status final

**PASS WITH WARNINGS**

Justificativa: os critérios 1 a 8 foram avaliados com evidências; o lote atende aos requisitos principais (wrappers corretos e sem recursão, `pthread_once` seguro, prioridades mapeadas, trace sem guard, desktop intocado). Os riscos documentados são P-01 e P-02 (MAJOR), e P-03 a P-10 (MINOR/OBSERVATION). Não é PASS, porque a verificação de build *from-scratch* e a ABI/precondição da afinidade dependem de passos que este ambiente não executou (hardware e pacote do jogo). Não é BLOCKED, porque a auditoria foi concluída com as evidências disponíveis.

**Recomendação objetiva: seguir para teste em hardware**, com as precondições 7.1a–c. Devolver ao DEV só se a verificação do `param.sfo` (7.1a) mostrar que o jogo não tem o bit de 7 cores e o CTO não aceitar a máscara ajustada.

---
*Observação de integridade:* nenhum código de produção foi alterado. Os artefatos desta auditoria estão em `qa-reports/` (`qa_check1–5.sh`, `qa_run_host.sh`, `qa_sfo.py`, `tmp_build/host/wrap_test.cpp`, `tmp_build/host/trace_test.cpp`). O disassembly completo em `qa-reports/tmp_build/psr_disasm.txt` deve ser removido.
