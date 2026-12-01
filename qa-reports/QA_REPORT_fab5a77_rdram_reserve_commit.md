## QA REPORT

### 1. Identificação
- Tarefa: Migração do RDRAM de "commit 1 GiB no boot" para reserve + commit sob demanda (Conker-PS4 model), para eliminar o SEGV radv_image_queue_family_mask (NULL VkImage após vmaCreateImage falhar por falta de direct memory) na transição cutscene→gameplay (Run #15).
- Componente: `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (submódulo), bloco `#if defined(__ORBIS__)`.
- Escopo: diff `b8da447 → fab5a77` (commit "ps4: reserve the game window, commit only used regions"), auditoria de código estática, sem execução no console.
- Data da auditoria: 2026-11-30

### 2. Resumo executivo
Auditei o diff e as premissas que ele assume (máscara de endereço, tamanho do heap, mirror do ROM, acessos kseg1, comparação com `docs/reference/conker-ps4/ps4_platform.cpp`).

Confirmado como correto:
- A janela reservada (1 GiB, 2 MiB alinhada) e a máscara `RECOMP_MEM_MASK = 0x3FFFFFFF` são consistentes: todo acesso mapeado via `MEM_*` cai em `[0, 1 GiB)`.
- A aritmética das regiões commitadas (32 MiB, 64 MiB, 18 MiB = 114 MiB) está certa. A região MMIO `0x23E00000+0x1200000 = 0x25000000` cobre SP/DPC/MI/VI/AI/PI/SI.
- A ordem é segura: o commit ocorre na thread principal antes de a thread de jogo existir, e o `mirror_rom_to_kseg1` ocorre depois em `start_game`.
- O caminho desktop (`_WIN32`/POSIX) não foi tocado.
- O padrão MAP_FIXED + munmap/retry é fiel à referência.

Problemas encontrados: nenhum CRITICAL confirmado. Há um risco HIGH não resolvido (regiões kseg1 fora do commit, que antes eram zeros silenciosos e agora viram SEGV), e diversas inconsistências de documentação e de premissas.

Não consegui confirmar o objetivo final (eliminar o SEGV): isso exige execução no console, que é proibida nesta auditoria. Não há nos logs do repositório nenhuma evidência do Run #15 nem da saída de `direct memory`.

Resultado geral: a mecânica do código está correta, mas a aprovação funcional é impossível sem o run no dispositivo.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (diff fab5a77 vs b8da447; linhas 1089–1180 do helper `ps4_rdram_commit`, 1222–1313 do bloco Orbis em `recomp::start`, 977 e 1024 para `mirror_rom_to_kseg1` e `init_heap`, 1320–1335 para a thread de jogo)
- `lib/N64ModernRuntime/librecomp/include/librecomp/addresses.hpp` (linhas 30–40: `mem_size`, `allocation_size`, `cart_handle`, `patch_rdram_start`, `mod_rdram_start`)
- `lib/N64ModernRuntime/librecomp/src/heap.cpp` (linhas 10–13, 34, 44–49: `init_heap`, span até o fim da janela)
- `lib/N64ModernRuntime/librecomp/src/pi.cpp` (linhas 154–167: `mirror_rom_to_kseg1`; 177–179: `phys_to_k1`; 287–305: `osCartRomInit_recomp` e `osDriveRomInit_recomp`)
- `lib/N64ModernRuntime/N64Recomp/include/recomp.h` (linha 128: `RECOMP_MEM_MASK 0x3FFFFFFFu`)
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (linha 67: `kRecompMemMask = 0x3FFFFFFFu`)
- `docs/reference/conker-ps4/ps4_platform.cpp` (linhas 36–39 constantes; 143–201 `ps4_vm_reserve`/`ps4_vm_commit`)
- `game.toml` (linhas 2886–2935: hooks de fragmentos; 2380–2401: manual_funcs de fragmentos com vram 0x82000000+, que são código recompilado)
- `logs/` (busca por "direct memory", "OUT OF DIRECT MEMORY", "committed_boot", "vmaCreateImage": sem resultados)

Observação de ambiente: o git do workspace recusa o repositório por "dubious ownership"; usei `git -c safe.directory=*` apenas para leitura, sem alterar a configuração global. O submódulo `lib/N64ModernRuntime` está em HEAD `fab5a77`.

### 4. Testes executados

| ID | Teste | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Existência e integridade dos commits citados | Confirmar a base do diff | `git cat-file -t` em fab5a77, b8da447, 2f26713, ea42b9a9 | fab5a77 e b8da447 existem; **2f26713 e ea42b9a9 não resolvem** | saída do git |
| T-02 | Conteúdo do diff | Escopo da mudança | `git diff b8da447 fab5a77 -- librecomp/src/recomp.cpp` | 142+/28-, apenas dentro de `#if defined(__ORBIS__)` | `recomp_old.cpp`/`recomp_new.cpp` em Temp |
| T-03 | Máscara de endereço | Todo acesso fica na janela de 1 GiB | Leitura de `RECOMP_MEM_MASK` e da fórmula `(vaddr - 0xFFFFFFFF80000000) & MASK` | **APROVADO**: `0x3FFFFFFF` em `N64Recomp/include/recomp.h:128` | grep |
| T-04 | Aritmética da janela e das regiões | Regiões dentro de `[0, 1 GiB)` e alinhadas | Cálculo manual | **APROVADO**: 0x0+0x2000000, 0x30000000+0x4000000 (≤0x40000000), 0x23E00000+0x1200000=0x25000000 | cálculo |
| T-05 | Cobertura do que o runtime toca no boot | Nenhum acesso a região não commitada | Varredura de `init_heap`, `mod_rdram_start`, `cart_handle`, `pi.cpp` `phys_to_k1` | **PARCIAL**: kseg0 e MMIO SP..SI cobertos; kseg1 `0xA0000000–0xA3DFFFFF`, `0xA5000000+` (ASIC/drive, base 0xA6000000 de `pi.cpp:301`), `0xA8000000` (SRAM/flash) e `0xBFC00000` (PIF) **não** cobertos | `pi.cpp:291,301`; `addresses.hpp:30` |
| T-06 | Ordem commit × mirror × thread | Sem race nem escrita antes do commit | Leitura de `start()` e `start_game()` | **APROVADO**: commit antes de `wait_for_game_started`; mirror em `start_game` L977 | `recomp.cpp:1320–1335, 977` |
| T-07 | Fidelidade ao Conker | Mesmo algoritmo de reserve/commit | Comparação linha a linha | **APROVADO COM DIVERGÊNCIA**: hints idênticos, REGION=2 MiB, MAP_FIXED=0x10, munmap+retry idênticos. **Diverge**: tipo de memória `3` (ref: `WB_ONION=0`) e prot `0x33` (ref: `0x3`) | `ps4_platform.cpp:36–39, 148, 177, 184` |
| T-08 | Tamanho do ROM vs 64 MiB commitados | Mirror não escreve além da região | Não medido (shell indisponível; sem tamanho em repo) | **INCONCLUSIVO**: depende de `baserom.z64`; mirror sem checagem de limite | `pi.cpp:162–166` |
| T-09 | Idempotência e bitmap | Commit repetível e sem race | Leitura do helper | **APROVADO**: array `uint8_t[512]` constant-init, único chamador é o boot | `recomp.cpp:1109–1111, 1117` |
| T-10 | Desktop intocado | Caminhos _WIN32/POSIX preservados | Diff | **APROVADO** | diff |
| T-11 | Reprodução do SEGV e do ganho de headroom no console | Confirmar o fim do OOM e o SEGV | **NÃO EXECUTADO** (proibido: console) | **PENDENTE** | — |
| T-12 | Evidência de logs do Run #15 | Validar a causa e o `committed_boot` | Busca em `logs/` | **BLOQUEADO**: nenhuma linha de "direct memory"/"OUT OF DIRECT MEMORY"/"committed_boot" no repositório | grep vazio |
| T-13 | Handler de crash reporta o vaddr (fail-closed) | Premissa de diagnóstico | Busca de SIGSEGV/si_addr no runtime | **INCONCLUSIVO**: nenhum handler encontrado em `librecomp/src`; o handler da plataforma PS4 não foi localizado | grep |
| T-14 | Build (ninja) e eboot ea42b9a9 | Build reproduzível | Não executado (sem ambiente de build autorizado) | **NÃO EXECUTADO**; eboot não verificável (objeto ausente) | — |

### 5. Problemas encontrados

**QA-01 — HIGH (risco não confirmado): regiões kseg1 fora do commit viram SEGV de guest**
- Descrição: antes, o 1 GiB inteiro era commitado e zeros. Agora as faixas não commitadas são `0x20000000–0x23DFFFFF` (kseg1 da RDRAM física 0–62 MiB), `0x25000000–0x2FFFFFFF` (incl. 64DD ASIC em `0xA5000000`, drive base `0xA6000000` de `pi.cpp:301`, SRAM/flash em `0xA8000000`) e `0x3FC00000` (PIF `0xBFC00000`). Um acesso a elas agora gera fault de host. A afirmação "MMIO 18 MiB cobre TODOS os registradores" está incorreta: cobre apenas `0xA3E00000–0xA4FFFFFF`.
- Severidade: HIGH (regressão potencial de boot). Não confirmado porque não há run.
- Arquivo/linha: `recomp.cpp` (boot_regions, linhas ~1273–1277); `pi.cpp:291,301`; `addresses.hpp:21–29` (comentário que afirma que as páginas zeradas dão semântica "sem dispositivo").
- Como reproduzir: boot até o entrypoint com `LeoDriveExist` ou acessos kseg1 (`0xA5xxxxxx`/`0xA6xxxxxx`) ativos; verificar fault no trace.
- Esperado: nenhum acesso a faixa não commitada, ou commit explícito dessas faixas.
- Observado: não testado. O comentário de `addresses.hpp` indica que `libleo` (LeoDriveExist) é chamado, o que torna o caso plausível.

**QA-02 — MEDIUM: O1-heap não é "unused" e pode exceder o commit**
- Descrição: `init_heap(rdram, mod_rdram_start + mod_ram_used)` roda no boot (`recomp.cpp:1024`); o span é `mem_size - off` (`heap.cpp:45`), ou seja, até `0x3FFFFFFF`. Só `0x81000000–0x81FFFFFF` (16 MiB) está commitado acima da base. O comentário do commit diz "O1-heap base (unused here)", o que é impreciso: a heap é inicializada, exportada a mods (`recomp_alloc`, `heap.cpp:34`) e usada por `mod_config_api.cpp:21`. Não há diretório `mods/` no repositório (glob vazio), portanto o risco prático é baixo, mas a documentação está errada.
- Severidade: MEDIUM (documentação e risco latente).
- Arquivo/linha: `recomp.cpp:1232–1233, 1024`; `heap.cpp:44–49`; `addresses.hpp:40`.
- Esperado: o comentário reflete o uso real; uma alocação acima de 16 MiB a partir da base deve ser barrada ou commitada sob demanda.

**QA-03 — LOW: `mirror_rom_to_kseg1` sem limite de tamanho**
- Descrição: escreve `rom.size()` bytes a partir de `0x30000000` sem comparar com os 64 MiB commitados. Se o ROM excedesse 64 MiB, haveria SEGV do host durante o boot.
- Severidade: LOW (Stadium é um ROM de 32 MiB, não medido nesta auditoria).
- Arquivo/linha: `pi.cpp:162–166`.
- Recomendação: `if (n > 0x04000000) { log; return; }`.

**QA-04 — LOW: divergência de tipo e proteção em relação ao Conker**
- Descrição: `kRdrMemoryType = 3` e `kRdrProtection = 0x33` (GPU+CPU) em vez de `WB_ONION (0)` e `PROT_CPU_RW (0x3)` da referência. Foi mantido do caminho antigo ("proven videoout_smoke"), mas a mensagem do commit não justifica a divergência. Tipo 3 (Garlic) é acessível pela GPU, o que pode afetar a pool de direct memory do RADV.
- Severidade: LOW.
- Arquivo/linha: `recomp.cpp:1123–1124`; `ps4_platform.cpp:37, 39`.

**QA-05 — LOW (documentação): intervalo MMIO e nome do bitmap**
- Descrição: o comentário de `recomp.cpp` diz `guest 0xA3F00000-0xA4FFFFFF`, mas a região começa em `0x23E00000` = `0xA3E00000`. A mensagem do commit diz `0xA3E00000-0xA5000000`. O "bitmap" é na verdade um array de bytes (`uint8_t[512]`); funcional, mas o nome induz a erro.
- Severidade: LOW.

**QA-06 — INFO: base de commit não resolve**
- Descrição: `2f26713` e `ea42b9a9` citados pelo CTO não existem no repositório. `fab5a77` e `b8da447` existem.
- Severidade: INFO. Não é possível verificar a cadeia de confiança do eboot a partir do repositório.

**QA-07 — MEDIUM (não resolvido): headroom e causalidade não comprovados**
- Descrição: a economia de ~910 MiB é aritmética (1024−114). Não há no repositório nenhum log que mostre o tamanho da pool de direct memory, o uso do RADV ou o `vmaCreateImage` falhando. A premissa "o SEGV vem do OOM de direct memory" está plausível, porém não comprovada nos artefatos disponíveis.
- Severidade: MEDIUM (risco de validação).

**QA-08 — INFO: a tese "fail-closed reporta o vaddr" não foi verificada**
- Descrição: não encontrei handler de SIGSEGV no `librecomp/src`. Se o handler da plataforma não reportar `si_addr` ou o vaddr do convidado, o diagnóstico de QA-01 fica cego.
- Severidade: INFO (inconclusivo).

### 6. Riscos identificados
- **Regressão de boot (QA-01)**: acessos kseg1 não commitados antes funcionavam com zeros e agora causam crash. Pode trocar um SEGV de RADV por outro SEGV, mais cedo, no boot.
- **Heap/mods (QA-02)**: alocação acima de 16 MiB a partir de `0x81000000` causa fault em qualquer caminho que use `recomp_alloc`.
- **Validação pendente (QA-07)**: sem run, não há prova de que o fix elimina o SEGV ou de que a pool tem headroom real.
- **Pool compartilhada (RADV/VMA)**: o tipo Garlic (3) pode competir com RADV de forma diferente da referência (QA-04).
- **Rastreabilidade**: a cadeia de commits citada pelo CTO não resolve (QA-06).

### 7. Recomendações
Para o DEV:
1. Corrigir o comentário sobre o O1-heap ("unused") e o intervalo MMIO (QA-02, QA-05).
2. Adicionar guarda de tamanho no `mirror_rom_to_kseg1` (QA-03).
3. Justificar na mensagem de commit ou alinhar com a referência o tipo `3` e a prot `0x33` (QA-04).
4. Avaliar commit explícito de `0xA5000000–0xA7FFFFFF` e `0xA8000000` (SRAM/flash) se algum acesso for confirmado, ou documentar que são fail-closed de propósito (QA-01).
5. Registrar a saída de `direct memory` e `committed_boot` do run no repositório (QA-07).

Para o CTO:
1. Tratar o run no dispositivo como o único teste de aceitação. O run deve capturar: `reserved=/committed_boot=`, qualquer `OUT OF DIRECT MEMORY`, e qualquer SIGSEGV com vaddr nas faixas listadas em QA-01 e QA-02.
2. Confirmar a origem de `2f26713` e `ea42b9a9` (QA-06).
3. Confirmar que o handler de crash reporta o endereço do fault (QA-08).

### 8. Status final

**BLOCKED**

Motivo: a aprovação funcional (SEGV eliminado, sem nova falha de boot) depende de execução no console, que está fora do escopo desta auditoria. Além disso, a cobertura kseg1 (QA-01) e o tamanho do ROM (T-08) estão inconclusivos. A mecânica do código está correta (itens 1, 4, 5, 6, 7 aprovados), mas não há como declarar PASS com testes obrigatórios pendentes.

**Recomendação: SEGUIR install+run**, como discovery run, com as seguintes condições:
- Capturar o trace de boot e tratar qualquer SIGSEGV com vaddr em `0x82000000–0x8FFFFFFF`, `0xA0000000–0xA3DFFFFF`, `0xA5000000–0xAFFFFFFF`, `0xBFC00000` como achado de QA-01/QA-02, não como sucesso.
- Não considerar o SEGV de RenderTarget resolvido até que a transição cutscene→gameplay passe com `committed_boot` e sem `OUT OF DIRECT MEMORY`.
- Itens QA-02, QA-03 e QA-05 podem ser corrigidos antes ou depois do run; QA-01 deve ser resolvido se o run mostrar acesso não commitado.
