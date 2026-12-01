## QA REPORT: RE-AUDITORIA (PASS/WARN/FAIL/BLOCKED)

### 1. Identificação
- Tarefa: re-auditoria independente das correções do QA REPORT (FAIL) + auditoria do Patch A (4030cd0).
- Componentes: ps4_game (eae1155, repo ps4/phase-5.3), lib/N64ModernRuntime (8f6deea, branch ps4/platform-adapters), n64recomp raiz (4030cd0, HEAD destacado), artefatos em rt64-ps4-artifacts/game/ e generated/.
- Data: 2026-11-29. Nada foi corrigido, nem instalado no console.

### 2. Resumo executivo
As correções declaradas pelo dev foram aplicadas e a parte de build/artefato está consistente: build13 limpo, eboot com hash idêntico ao registrado, span medido bate, gerador compilado depois da última edição de fonte. O Patch A passou nos testes de consistência estrutural que consegui fazer no gerado (41.450 wrappers, 0 divergências).

Porém a correção do QA-01 (eae1155 + 8f6deea) introduziu um **novo CRITICAL**: a ROM deixou de ter caminho de carga no console. A ROM só entra na memória por `load_stored_rom`, que lê o cache em `config_path`. Esse cache não cabe no save-data mount (1024 blocos = 32 MiB; ROM = 33.554.432 B = 32 MiB exatos). A falha de escrita é tratada como "esperada" e a ROM "é lida do pacote de novo", o que é **falso no código**: não existe leitura do pacote. O jogo segue com ROM vazia.

**Veredicto: FAIL** (CRITICAL novo: RC-01).

### 3. Arquivos analisados
- ps4_game/main_ps4.cpp, ps4_game/ps4_shims.cpp, ps4_game/CMakeLists.txt (diff eae1155)
- lib/N64ModernRuntime/librecomp/src/recomp.cpp (initialize_mods 102–127, select_rom ~430–443, load_stored_rom 246–263, wait_for_game_started 856–866, scan_mod_folder), pi.cpp (diff 8f6deea), platform/ps4.cpp
- n64recomp/src/main.cpp, n64recomp/src/recompilation.cpp (diff 4030cd0), n64recomp/src/cgenerator.cpp (emit_function_call_lookup)
- generated/ (dispatch_aliases.c, funcs_*.c, recomp_overlays.inl, lookup.cpp, funcs.h)
- lib/N64ModernRuntime/N64Recomp/src/symbol_lists.cpp; librecomp/src/overlays.cpp (3848–3905, 4160–4180)
- Artefatos: rt64-ps4-artifacts/game/{eboot.bin, ps4_game, SHA256SUMS.txt, NOTES.txt}; /tmp/ps4_game_build13.log; /tmp/ps4-game-build/build.ninja; disasm/build/pokestadium-us.elf (nm)
- Scripts de verificação criados em qa-reports/: reaudit_patchA_check.py, reaudit_patchA_nontemplate.py, reaudit_patchA_full_coverage.py, reaudit_patchA_lookup_resolution.py, reaudit_patchA_lookup_classify.py

### 4. Testes executados

| ID | Item | Procedimento | Resultado | Evidência |
|---|---|---|---|---|
| R-01 | Commits e branches | `git branch --contains` | APROVADO: eae1155 e 8f6deea em ps4/phase-5.3 e ps4/platform-adapters. 4030cd0 SÓ em HEAD destacado (repo n64recomp) → WARN | git |
| R-02 | Hash do eboot | `sha256sum` em rt64-ps4-artifacts/game/eboot.bin | APROVADO: 212becb8…3b28 (= SHA256SUMS). Tamanho 165.843.584 B = informado | sha256sum |
| R-03 | Hash do ELF | sha256sum ps4_game | APROVADO: 2d092373…157d (= SHA256SUMS) | sha256sum |
| R-04 | Span | readelf -lW ps4_game (LOADs) | APROVADO: max(va+memsz)=0x0BB4A648 = 187.29 MiB; tamanho ELF 169.609.720 B | readelf |
| R-05 | Margem vs teto | 0x1C000000 − 0x0BB4A648 | APROVADO: ≈ 260 MiB de folga (a folga de 8,7 MiB que eu tinha medido era do artefato antigo de 00:51) | cálculo |
| R-06 | Build limpo | build13 log | APROVADO: "[186/186]", BUILD_RC=True, 0 "error/FAILED/undefined/multiple definition". Obs.: é incremental (184 objetos RecompiledFuncs + link); main_ps4/ps4_shims/pi/recomp não foram recompilados em build13 — vieram do build12 (03:23), posterior às edições de 02:32–02:33 | log |
| R-07 | Flags -O2 e sem ThinLTO | build.ninja (182 −O2 no RecompiledFuncs; nenhum -flto/-Oz) | APROVADO | build.ninja |
| R-08 | Árvore = HEAD | git status: ps4_game/ e librecomp/ sem diff | APROVADO | git status |
| R-09 | Gerador newer que fonte | stat: main.cpp 03:30:53; dispatch_aliases.c 03:31:56; binário /tmp/n64recomp-build/N64Recomp newer que main.cpp | APROVADO (rastreabilidade por timestamp; não há hash do binário) | stat, find |
| R-10 | generated/ no git | git ls-files generated → 0 | WARN: o C gerado NÃO é versionado; não é reproduzível só pelos commits (depende da ROM + toolchain do gerador) | git |
| R-11 | NOTES.txt do artefato | leitura | WARN: NOTES.txt diz "game code: -Oz" — o build é -O2 (eae1155). Documento de artefato desatualizado | NOTES.txt |
| R-12 | Mensagem do commit eae1155 (-Oz→-O2, "span 187.29 MiB", ".text 115.31 MB") vs comentário em CMake ("~56 MB") | comparação | WARN: inconsistência documental (56 MB no comentário, 115.31 MB no commit) | CMakeLists.txt:65–70 |
| R-13 | QA-01 item 1: config_path = save-data mount | main_ps4.cpp:255 (initialize) e sem register /app0 | APROVADO no código (a sobrescrita foi removida). MAS ver RC-01 | diff eae1155 |
| R-14 | QA-01 item 2: initialize_mods tolerante | recomp.cpp:103–125 (__ORBIS__ com error_code e log) | APROVADO. scan_mod_folder já usa error_code (mods.cpp:833–837) → sem throw | diff, mods.cpp |
| R-15 | QA-01 item 3: save com log | pi.cpp:412–425 (ofstream e write checados, fprintf) | APROVADO com WARN: a checagem de write e o log são **sem guarda** → também rodam no desktop (mudança de comportamento não declarada: o desktop agora exibe message_box em falha de save) | diff 8f6deea |
| R-16 | QA-01 item 4: write_file logado | recomp.cpp ~433–441 | APROVADO como logging, mas a premissa do comentário é FALSA (ver RC-01) | diff |
| R-17 | QA-02: ponte só sob __ORBIS__ | pi.cpp:375–380, 385–403 | APROVADO: include e uso guardados; desktop com expressões originais | diff |
| R-18 | QA-07: comentário do shim | ps4_shims.cpp:3–10 | APROVADO. Verificação do símbolo no libc++.a já feita (T) | diff, nm |
| R-19 | Patch A — wrappers (correção semântica) | script full_coverage: 41.450 wrappers; entry==literal; mãe com definição única; mãe com switch; 0 entradas sem `case` | APROVADO | script |
| R-20 | Patch A — self-check cobre emissão | output em output_func_path (main.cpp:2652 dispatch_aliases.c; 2160/2183 funcs; 2382 por função) → coberto. Replica do regex: 14 nomes `_recomp` referenciados, 0 faltando | APROVADO com WARN: o check só cobre `*_recomp` em `*.c` (não lookup.cpp / recomp_overlays.inl); roda no FIM de main (arquivos já escritos); `if (dir_ec) return;` = fail-open | main.cpp:1655–1690, 2921 |
| R-21 | Patch A — reimplementados via lookup resolvem? | script classify: 129 alvos LOOKUP_FUNC: 65 reimplementados (têm `.func = <nome>_recomp` em recomp_overlays.inl, rom_size 0 — resolvem); 63 de `ignored_funcs` + osSetTime (1) SEM entrada no inl | WARN/FAIL-parcial: ver RC-02 | scripts |
| R-22 | Patch B revertido | constantes 0x2000 / 256 idênticas ao upstream (recompilation.cpp:1651–1652); diff do 4030cd0 só adiciona comentário; sem resíduo no repo | APROVADO (reversão limpa; sem commit próprio do B, então a prova é o estado final) | git, grep |
| R-23 | Fallback do lookup-miss para os 64 sem entrada | overlays.cpp: self-heal → reject → B3 JIT (tcc stub: falha no PS4) → fragmento → interp floor (4168–4174) | APROVADO no mecanismo (sem abort: o interp floor executa a MIPS). Comportamento real não testado | código |
| R-24 | ROM carregada no PS4 (boot) | grep set_rom_contents: só recomp.cpp:261 (load_stored_rom, lê config_path); select_rom (recomp.cpp ~368–443) não guarda ROM; wait_for_game_started (recomp.cpp:860–872) segue após falha | REPROVADO: CRITICAL (RC-01) | código |
| R-25 | Espaço do save-data | ps4_game main_ps4.cpp:255: blocks=1024; ROM 33.554.432 B; baserom.z64 = 33.554.432 B | REPROVADO: ROM não cabe no mount (assumindo bloco de 32 KiB; verificar nos headers do SDK) | cálculo |
| R-26 | Testes desktop (build do desktop) | — | NÃO EXECUTADO | — |
| R-27 | Execução no console / logs | — | NÃO EXECUTADO (regra: CTO orquestra o console) | — |

### 5. Problemas encontrados

**RC-01 — CRITICAL (novo) — ROM não é carregada no console após o fix do QA-01**
- Arquivos/linhas: `librecomp/src/recomp.cpp:246–263` (load_stored_rom lê só config_path), `recomp.cpp:~433–441` (select_rom: write_file falha → só log), `recomp.cpp:860–872` (wait_for_game_started: falha → message_box e continua com ROM vazia), `ps4_game/main_ps4.cpp:255` (blocks 1024 = 32 MiB) e `main_ps4.cpp:~331` (ROM em /app0/baserom.z64, usada só para validação).
- Premissa do commit 8f6deea ("the ROM is simply read from the package again") não tem código que a sustente: não há leitura do pacote em nenhum caminho de start_game.
- Reprodução (estática): sequência de boot → select_rom ok → write cache falha (32 MiB > mount) → start_game → load_stored_rom false → message_box + mirror de ROM vazia.
- Esperado: a ROM validada fica disponível para o jogo (memória ou arquivo gravável).
- Observado (código): ROM nunca é setada; jogo sem cartucho.
- Recomendação ao dev: `select_rom` deve manter o conteúdo validado (set_rom_contents) no próprio boot, ou o cache deve ir a outro diretório gravável. Não corrigido por mim.

**RC-02 — MEDIUM/HIGH (risco) — 63 alvos `ignored_funcs` sem entrada de lookup, com call sites reais**
- Origem: generator 4030cd0 (`recompilation.cpp:836–850, 940–947`) passou a emitir `LOOKUP_FUNC(0x…)` para reimplementados e ignorados. Os ignorados não têm shim em `recomp_overlays.inl`.
- Call sites em generated/ (contagem): `__osLeoAbnormalResume` 144; `__osSpRawStartDma` 44; `__osSetSR` 17; `__osPiGetAccess` 14; `__osGetSR` 16; `__osDispatchThread` 13; `osSetTime` 1 (fora das duas listas); e mais ~55 alvos.
- Comportamento: miss → interp floor executa o código MIPS da ROM. Não há abort, mas cada chamada passa pelo caminho de lookup-miss (custo por frame em rotas quentes como `__osLeoAbnormalResume`/`__osSpRawStartDma`).
- Risco: rodar o código real de `__osDispatchThread`/`__osPopThread`/`__osEnqueueThread` interpretado contra o scheduler nativo do runtime pode corromper filas de thread. Não há evidência de execução que descarte isso.
- Antes do 4030cd0 esses calls quebravam o link (20 undefined no build12). Agora linkam e mascaram o problema. A mudança troca erro de link por comportamento de runtime não testado.
- Recomendação: classificar os 63 (interpretar vs reimplementar), e medir `lookup-miss`/`interp` no console antes de promover.

**RC-03 — LOW/WARN — Desktop com mudança de comportamento não declarada (save)**
- `librecomp/src/pi.cpp:412–425`: verificação de write/open e `message_box` em falha agora valem para o desktop. O commit diz que o desktop ficou igual. (Mudança aceitável, mas tem de ser declarada.)

**RC-04 — LOW/WARN — Rastreabilidade do gerador**
- 4030cd0 só está no HEAD destacado do repo `n64recomp` (sem branch). Risco de perda em `git gc`. Gerador compilado em /tmp/n64recomp-build/N64Recomp (não versionado).
- `generated/` não versionado (R-10).

**RC-05 — LOW/WARN — Docs de artefato e comentários inconsistentes**
- NOTES.txt "-Oz" (R-11); comentário de CMake "~56 MB" vs commit "115.31 MB" (R-12).

**RC-06 — LOW — self-check incompleto e fail-open**
- R-20: sem varredura de lookup.cpp / recomp_overlays.inl; `if (dir_ec) return;` pula a checagem silenciosamente.

### 6. Riscos identificados
- Console: sem ROM → boot não passa do primeiro uso de cart (RC-01). É o risco dominante antes de qualquer teste de jogo.
- Desempenho e estabilidade: 64 alvos de lookup-miss em rotas de DMA/thread (RC-02).
- Reprodutibilidade: gerado não versionado; artefato depende de ferramenta não commitada (RC-04).
- Segurança/robustez: sem alteração relevante.

### 7. Recomendações
Ao DEV:
1. Corrigir RC-01 (ROM em memória no boot, ou cache em diretório gravável com espaço). Ajustar o comentário de 8f6deea, que descreve um caminho inexistente.
2. Classificar os 63 ignorados (RC-02) e medir no console.
3. Commitar 4030cd0 em branch nomeada; versionar generated/ ou registrar hash do gerador + ROM (RC-04).
4. Corrigir NOTES.txt e o comentário de CMake (RC-05).
5. Fechar o self-check (RC-06): varrer lookup.cpp/inl e não ignorar dir_ec.

Ao CTO:
- Não promover o eboot de 04:21 ao console como "boot ok" antes de RC-01. A auditoria de artefato está aprovada, mas o artefato não carrega a ROM.
- Re-auditar após RC-01 e a classificação de RC-02.

### 8. Status final

**FAIL**

Motivo: RC-01 (CRITICAL). Itens de artefato e Patch A estão aprovados ou com WARN. Não há teste de execução no console nem build do desktop; não são evidência de PASS.
