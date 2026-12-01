## QA REPORT

### 1. Identificação
- Tarefa: Auditoria independente — cadeia de fixes PS4 (Orbis) que sustenta o build atual do PokemonStadiumRecomp (SYSTEM_IMAGE_ALLOC_ERROR / Patch A em paralelo).
- Componente: lib/N64ModernRuntime (ps4/platform-adapters), N64Recomp (submódulo, 459b146), repo principal (ps4/phase-5.3), ps4_game/, extras.c.
- Escopo: commits b846ba9, c0ff602 (runtime), 459b146 (N64Recomp), dbbe779, 88eabb0, 24e741b, da17df6, e9b19b1, 0fb9fdc, 7526b2b, 6776f1c, 5b27b04 (repo principal) + estado de árvore de trabalho (não commitado).
- Data da auditoria: 2026-11-29 (horário local, aprox. 02:20–02:30 -0300).

### 2. Resumo executivo
Auditoria estática e de integração por leitura de código, diffs, logs e artefatos de build existentes. **Nenhum build/teste foi executado por este QA** (ambiente e instrução: somente leitura sobre produção; não foi feito reconfigure/ninja). Os pontos validados com evidência:

- Ponte u8/path, cuchar guard, equivalência do `string_view`, caps dos rings (todos potência de 2 onde há máscara), isolamento dos rings funcionais de áudio: **OK**.
- Símbolo alvo do forwarder `__libcpp_atomic_wait` confirmado no `libc++.a` do SDK: **OK**.
- Símbolos dos arquivos excluídos não são referenciados pelo código compilado: **OK**.
- Premissa do corte de rings (teto 0x1C000000): o ELF `ps4_game` de 00:51 termina em 0x1B744E08, com folga ≈ 8,7 MiB: **consistente**.

Porém há **1 falha CRITICAL** no boot completo (`main_ps4.cpp:264` sobrescreve o diretório de save montado em `main_ps4.cpp:255`, apontando `config_path` para `/app0`, read-only). Consequências estáticas: `recomp::start` lança exceção em `initialize_mods()` (recomp.cpp:105/966), saves nunca persistem (pi.cpp:385–389 + ofstream não verificado), e a escrita do cache de ROM falha silenciosamente (recomp.cpp:416). Além disso, o artefato de build auditável (`eboot.bin`/`ps4_game` 00:51) **não corresponde** ao estado da árvore (CMakeLists alterado às 02:19 com mudança de flags não commitada; build10 interrompido antes do link).

**Veredicto: FAIL.**

### 3. Arquivos analisados
- lib/N64ModernRuntime/librecomp/src/u8_path.hpp (novo, b846ba9)
- lib/N64ModernRuntime/librecomp/src/pi.cpp (linhas 60–70, 365–395, 425–445, 533)
- lib/N64ModernRuntime/librecomp/src/recomp.cpp (26–32, 71–140, 175–245, 368–425, 715–745, 820–850, 925–975)
- lib/N64ModernRuntime/librecomp/src/files.cpp (b846ba9)
- lib/N64ModernRuntime/librecomp/src/overlays.cpp (2434–2437, 3499–3575, 3640–3710, 3808–3840, 3905–3950, 4252–4270, 4831+ [PSR_TCC_DEV_TOOLS])
- lib/N64ModernRuntime/librecomp/src/sp.cpp (145–165)
- lib/N64ModernRuntime/librecomp/src/platform/ps4.cpp
- lib/N64ModernRuntime/librecomp/CMakeLists.txt (66–103)
- lib/N64ModernRuntime/ultramodern/src/audio.cpp (25–90, 190–215)
- lib/N64ModernRuntime/ultramodern/src/threadqueue.cpp (100–220)
- lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp (55–130, 152–200, 450–495)
- lib/N64ModernRuntime/ultramodern/src/ultra_trace.cpp (40–90, 160–235)
- lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp (62, 105, 265–272)
- lib/N64ModernRuntime/ultramodern/src/error_handling.cpp, platform/ps4/{audio,input,savedata}.cpp
- lib/N64ModernRuntime/N64Recomp/src/mod_symbols.cpp (295–301, 317–329; 459b146)
- lib/N64ModernRuntime/N64Recomp/CMakeLists.txt (179–191: target LiveRecomp)
- extras.c (183–192, 500, 612–625, 700–715, 855–875, 895–950 + demais rings)
- ps4_game/CMakeLists.txt (árvore de trabalho e HEAD 88eabb0)
- ps4_game/main_ps4.cpp, ps4_game/ps4_shims.cpp, ps4_game/psr_ps4_dbg_state.cpp, ps4_game/tcc_recompiler_stub.cpp, ps4_game/tcc_stub/recompiler/tcc_recompiler.h
- src/main/main.cpp (1891–1906, 1944–2040, 2096–2125, 2155–2215, 2237–2300, 2426–2489)
- src/main/rt64_render_context.cpp (374–398), register_overlays.cpp, rsp_aspmain_hook.cpp, transfer_pak.cpp, gb_audio.cpp (referências)
- n64recomp/include/recompiler/tcc_recompiler.h (API real, para comparar com o stub)
- n64recomp/src/main.cpp (Patch A — localizado, não auditado: sem commit)
- Artefatos: /tmp/ps4-game-build (CMakeCache, .ninja_log, ps4_game, eboot.bin), /tmp/ps4_game_build10.log, /tmp/ps4_game_final.log
- SDK: orbis-sdk-v1/sdk/lib/libc++.a (nm)

### 4. Testes executados

| ID | Teste | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Diff dos commits do runtime | Conferir escopo exato | `git show b846ba9`, `c0ff602`, `dbbe779`, `459b146` | APROVADO (escopo confere) | Saídas de git |
| T-02 | Gitlink do N64Recomp | Submódulo apontando ao commit auditado | `git ls-tree HEAD N64Recomp` | APROVADO: 459b146 | ls-tree |
| T-03 | Submódulo sujo | Árvore reprodutível | `git status` em N64Recomp | REPROVADO (WARN): `ares-bridge/third_party/ares` modificado, não commitado | git status |
| T-04 | cuchar guard | Nenhum símbolo de `<cuchar>` no recomp.cpp | grep de mbrtoc16/c16rtomb/mbrtoc32/c32rtomb/mbstate/char16 | APROVADO: nenhum uso; include guardado (recomp.cpp:29–31) | grep |
| T-05 | Escopo do `operator/` global | Sem ambiguidade no desktop | leitura de u8_path.hpp:19–26 e uso | APROVADO: guardado por `__ORBIS__` | u8_path.hpp |
| T-06 | Uso de u8_to_path fora de guard | Desktop inalterado (alegação do commit) | leitura de pi.cpp:384–389 | REPROVADO (MEDIUM): usado sem `#if` em todas as plataformas | pi.cpp:387, 389 |
| T-07 | Equivalência mod_symbols | `{p, p+len}` ≡ `{p, len}` | análise de semântica do string_view + bounds check | APROVADO (equivalente para len≥0; len=0 ok) | mod_symbols.cpp:295–301, 317–329 |
| T-08 | Caps dos rings são potência de 2 (onde há máscara) | Índices corretos | leitura de cada ring + teste de potência | APROVADO: 1024, 8192, 8192, 32768, 2048, 32768 (&mask); 4096 (boot, clamp `b<cap`) e 4096 (gbtower, `%`) ok; QCAP=128 usa `%` (não exige potência) | audio.cpp:38–40,62,197; threadqueue.cpp:110–216; mesgqueue.cpp:79–120,194; ultra_trace.cpp:46–62,164–194; extras.c:186–192,500,618–623,713,870 |
| T-09 | Rings funcionais intocados | voice/adpcm/gbcart/AFX/WT/MBP/GDL não alterados | diff de c0ff602 e dbbe779 + grep de caps | APROVADO: diff só altera os 9 caps de diagnóstico | diffs |
| T-10 | Consumidores assumem tamanho original | Sem constantes espelhadas | grep de 65536/262144/16384/32768 e cap accessors | APROVADO: consumidores usam os accessors/`%`/máscara | grep (excl. generated/) |
| T-11 | Forwarder atomic_wait existe no SDK | Símbolo alvo válido | `nm -A --defined-only libc++.a` | APROVADO: `_ZNSt3__120__libcpp_atomic_waitEPVKvi` = T | nm |
| T-12 | Semântica do 2º parâmetro | Ordem de memória vs valor | leitura do shim + uso (`game_status.wait`, recomp.cpp:829) | WARN: é o valor de contenção (old value), não a ordem; comentário errado; truncamento long→int seguro p/ word de 32 bits | ps4_shims.cpp:3–7, 22–31 |
| T-13 | Pareamento wait/notify | Mesmo caminho | `game_status.notify_all()` (recomp.cpp:719,733) | APROVADO (sem parâmetro de largura no notify) | recomp.cpp |
| T-14 | psr_post_mortem_dump no-op | Callers não dependem do retorno | callers mesgqueue.cpp:480, overlays.cpp:4266 | APROVADO (void; resultado ignorado; perde só o report) | idem |
| T-15 | Símbolos de arquivos excluídos | Nenhuma referência não resolvida/weak | grep de psr_*/pkmnstadium::dbg::/ares/recompui/SDL em código compilado | APROVADO: `psr_post_mortem_dump` coberto por shim; `dbg::*` usados (sp.cpp:154–155, rt64_render_context.cpp:374–395) existem em psr_ps4_dbg_state.cpp | grep |
| T-16 | -lSceSystemService removido | Import ausente | grep no CMake e no main_ps4 | APROVADO (só comentários) | ps4_game/CMakeLists.txt:176–177 |
| T-17 | -U__FreeBSD__ no alvo certo | sljit usa alocador Posix | `TARGET LiveRecomp` é criado em N64Recomp/CMakeLists.txt:179–191 e linkado pelo librecomp (CMakeLists:101–103) | APROVADO (alvo existe ao checar `if(TARGET)`) — não verificado no objeto | CMake |
| T-18 | Estado do build auditável | Artefato = fonte auditada | `ls`/timestamps + `.ninja_log` + build10.log | REPROVADO: build10 "interrupted by user" antes do link; ps4_game/eboot.bin 00:51 < libRecompiledFuncs.a 01:57; CMake alterado 02:19 | /tmp logs |
| T-19 | Span ELF vs teto 0x1C000000 | Premissa do corte de rings | `readelf -lW /tmp/ps4-game-build/ps4_game` | APROVADO (artefato 00:51): último LOAD termina em 0x1B744E08; folga ≈ 8,7 MiB | readelf |
| T-20 | Layouts de áudio (voice/secondary) | Igualdade com desktop | comparação main_ps4.cpp:301–327 × main.cpp:2237–2281 | APROVADO (valores idênticos) | ambos |
| T-21 | ROM/registro do jogo | Igualdade com desktop | comparação main_ps4.cpp:263–291 × main.cpp:2170–2210 | APROVADO (hash, game_id, save_type, on_init) | ambos |
| T-22 | Default de preemption | Mesmo default | scheduler_tick.cpp:62 (`g_enabled{true}`) | APROVADO (PS4 não chama o setter, mas o default é o mesmo) | scheduler_tick.cpp |
| T-23 | Adapters de áudio/input | Callbacks obrigatórios presentes | platform/ps4/audio.cpp:341–347; input.cpp:209–216 | APROVADO (queue/frames/freq/poll/get/rumble/device_info) | adapters |
| T-24 | Transfer Pak no PS4 | Paridade de detecção | input.cpp:193–197 (`connected_pak = None` sempre) vs main.cpp:1606,1735–1774 | REPROVADO (MEDIUM): Transfer Pak nunca detectado | idem |
| T-25 | Caminhos de escrita em /app0 | Persistência e boot funcionam | trace de config_path (main_ps4:255 → :264; ps4.cpp:19; recomp.cpp:85–86, 105, 202, 416, 966) | REPROVADO (CRITICAL) | ver QA-01 |
| T-26 | Tcc stub: API e fallback | Sem crash quando chamado | comparação com n64recomp/include/recompiler/tcc_recompiler.h; caminho overlays.cpp:3563–3567, 3655, 3808–3840, 3905–3950 | WARN: assinatura OK; sem `state` no stub (header real:72); fallback gracioso mas JIT morto no PS4 | ver QA-05/06 |
| T-27 | Sinais do crash handler | Sinais corretos, sem conflito | main_ps4.cpp:96–122; grep de sigaction/signal no runtime (nenhum) | APROVADO (SEGV/BUS/ILL/FPE/SYS/ABRT); WARN de async-signal-safety (LOW) | main_ps4.cpp |
| T-28 | file_log em /data | Escrita no sandbox | main_ps4.cpp:69–76 | NÃO VERIFICADO diretamente (há logs de gate em logs/console/ de execuções anteriores — evidência indireta) | logs/console/ |
| T-29 | Build desktop (não quebrou?) | Compilar desktop | — | NÃO EXECUTADO | — |
| T-30 | Testes unitários/integração do runtime | — | — | NÃO EXECUTADO (inexistentes/não solicitados neste escopo) | — |

### 5. Problemas encontrados

**QA-01 — CRITICAL — config_path sobrescrito por /app0 após o mount de save**
- Arquivos/linhas: `ps4_game/main_ps4.cpp:255` (initialize_ps4_storage → `register_config_path(mount)` em `librecomp/src/platform/ps4.cpp:19`) e `ps4_game/main_ps4.cpp:264` (`register_config_path("/app0")`).
- Efeitos verificados por leitura de código:
  - `recomp::start` → `recomp::mods::initialize_mods()` (recomp.cpp:966, def. 103–108): `create_directories(config_path / mods_directory)` (sem `error_code`) lança `filesystem_error` em `/app0` read-only → exceção sai de `recomp::start` → terminate (o jogo não chega ao loop).
  - Saves: `set_save_file_path` (pi.cpp:385–389) → `/app0/saves/...`; `update_save_file` (pi.cpp:430+) abre `ofstream` sem checar falha → progresso nunca persiste (perda de dados silenciosa).
  - ROM cache: `select_rom` ignora o retorno de `write_file` (recomp.cpp:416 retorna `Good` mesmo sem gravar); `wait_for_game_started` → `load_stored_rom` falha (recomp.cpp:835) → `message_box` e segue sem ROM.
- Como reproduzir: análise estática acima; confirmar no console: log `[PSR] save data mounted` seguido de falha/terminate em `recomp::start`, e ausência de `/data`-persistência de save.
- Esperado: `config_path` aponta para o save-data mount (ou um diretório gravável), e `/app0` apenas para assets somente leitura.
- Observado: `config_path` = `/app0` após a linha 264.
- Nota: a severidade assume `/app0` read-only (comportamento padrão do sandbox PS4). Confirmar no console.

**QA-02 — MEDIUM — u8_to_path sem guard de plataforma (contradiz o commit)**
- Arquivo: `librecomp/src/pi.cpp:387, 389` (uso de `recomp::u8_to_path`, ponte de u8_path.hpp:13–15).
- Descrição: o commit b846ba9 diz "Desktop builds keep the original expressions", mas pi.cpp usa a ponte em todas as plataformas. No Windows, `path(const char*)` interpreta os bytes UTF-8 como ANSI, enquanto `path / u8string` é UTF-8 nativo: nomes não-ASCII mudariam no desktop. Hoje os nomes são ASCII, então não há impacto atual (latente).
- Esperado: desktop byte-idêntico ao original.
- Observado: ponte não guardada.

**QA-03 — MEDIUM — Build auditável não corresponde ao código (drift de árvore e build interrompido)**
- Evidências: `ps4_game/CMakeLists.txt` modificado às 02:19 (não commitado): `-Oz`→`-O2` e remoção de `-flto=thin` nas opções de compilação e link; `/tmp/ps4_game_build10.log` termina com "ninja: build stopped: interrupted by user" antes do link; `ps4_game`/`eboot.bin` são de 00:51 (anteriores a `libRecompiledFuncs.a` de 01:57).
- Impacto: o eboot que o dev possa estar testando não é reprodutível a partir de HEAD nem da árvore atual.
- Ações: rebuild limpo do HEAD e da árvore; registrar hash do eboot.
- Outros itens de árvore: `N64Recomp/ares-bridge/third_party/ares` modificado (não commitado); arquivo untracked `" em"` na raiz; `_race_coredump.ps1` untracked; `disasm` (submódulo) modificado.

**QA-04 — MEDIUM — Transfer Pak nunca detectado no PS4**
- Arquivo: `lib/N64ModernRuntime/ultramodern/src/platform/ps4/input.cpp:193–197` (`connected_pak = Pak::None`) vs `src/main/main.cpp:1606, 1735–1774` (`transfer_pak::has_transfer_pak`).
- Impacto: funcionalidades do Transfer Pak (GB Tower/cart) desligadas no build PS4. Não bloqueia o boot, mas é perda de paridade.

**QA-05 — MEDIUM — JIT tier (default ON) morto no PS4 pelo stub**
- Arquivos: `overlays.cpp:3808–3840` (default ON), `3563–3567` (`recompile_function_tcc` → `!good()` → erro), `3905–3950` (falha → abort). Stub: `ps4_game/tcc_recompiler_stub.cpp:31–38`.
- Comportamento: falha sempre, mas de forma controlada (sem crash). Não há recuperação de gaps de seção estática, que o desktop (com libtcc) recupera. Cada tentativa executa a emissão do CGenerator e usa um worker de 256 MiB antes de falhar (custo, LOW).
- Classificação: graceful (PASS para o item de crash) + perda de paridade (MEDIUM).

**QA-06 — LOW — Stub do tcc diverge do header real**
- Arquivo: `ps4_game/tcc_stub/recompiler/tcc_recompiler.h` vs `n64recomp/include/recompiler/tcc_recompiler.h:51–72` (o real tem `void* state`; o stub não). O comentário "Keep this in sync" não é verdadeiro. Hoje não há acesso a `state` no runtime PS4 (compila), mas qualquer uso futuro será ABI-incompatível.

**QA-07 — LOW — Documentação incorreta no shim de atomic_wait**
- Arquivo: `ps4_game/ps4_shims.cpp:3–7, 29–31`. O 2º parâmetro é o valor de contenção (expected), não "a ordem de memória"; o nome `order` também está errado. Truncamento para `int` é seguro para words de 32 bits (único uso: `game_status`, recomp.cpp:829). Se algum `atomic<uint64_t>::wait` for introduzido, o shim quebra silenciosamente.

**QA-08 — LOW — Ring de qstates pode descartar silenciosamente**
- Arquivo: `ultramodern/src/mesgqueue.cpp:110, 116–124`. Com QCAP=128 e probe linear, mais de 128 filas distintas fazem `qstate_push` descartar eventos sem aviso. Diagnóstico apenas.

**QA-09 — LOW — Contadores de frame zerados no PS4 (diagnóstico)**
- Arquivos: `ps4_game/main_ps4.cpp:216–218` (vi_callback vazio) vs `src/main/main.cpp:2456–2463`. `librecomp/src/sp.cpp:154–155` grava frame/send_dl no ring: valores ficam em 0. Só diagnóstico, sem efeito funcional.

**QA-10 — LOW (pré-existente) — Checagem de limites com soma uint32 em mod_symbols**
- Arquivo: `N64Recomp/src/mod_symbols.cpp:295, 317` (e análogos): `start + size > string_data_size` pode dar wrap em uint32, passando a checagem; o `string_view` então lê fora do buffer. Não foi introduzido por 459b146. Mods são entrada não confiável.

**QA-11 — LOW — Handler de sinal não é async-signal-safe**
- Arquivo: `ps4_game/main_ps4.cpp:96–110`. Usa snprintf/sceKernelDebugOutText/write/fsync dentro do handler. Risco de deadlock se a falha ocorrer dentro de stdio/malloc. Aceitável como diagnóstico, mas registrar.

**QA-12 — INFO — Diferenças de boot desktop × PS4 aceitas**
- Voz/áudio, ROM, overlays, RSP hooks, transfer_pak::initialize e preemption default: equivalentes (T-20..T-22).
- `error_message_box` do PS4 só loga (main_ps4.cpp:208–210); o desktop também grava last_error.log e mostra dialog (main.cpp:1891–1906). O `quick_exit` continua separado no runtime (error_handling.cpp:22–30).
- `psr_post_mortem_dump` no-op (ps4_shims.cpp:16–20): perda do last_run_report no PS4.
- `<ctime>` não incluído em main_ps4.cpp (`time()` na linha 233): compila por transitividade.

**QA-13 — INFO — Patch A (dedup de geração)**
- Localizado apenas em `n64recomp/src/main.cpp` (árvore raiz; `register_static_interior_dispatch_aliases`), sem commit. O submódulo usado pelo runtime PS4 não contém a mudança. **Não auditado** (fora do escopo de commits; sem diff estável). A mudança de `-Oz`→`-O2` do CMake depende dela.

### 6. Riscos identificados
- **Perda de dados (saves)**: QA-01 — saves silenciosamente não persistem; o jogador perde progresso sem aviso.
- **Boot abortado**: QA-01 — `recomp::start` lança antes do loop; o relatório de "pre-main" continuaria escondido por esta falha depois de resolver o SYSTEM_IMAGE_ALLOC_ERROR.
- **Reprodutibilidade**: QA-03 — resultados de console podem vir de artefato não correspondente ao código.
- **Tamanho/limite de imagem**: o corte de rings deu folga de ≈ 8,7 MiB no artefato de 00:51. Qualquer crescimento (ex.: reintrodução de -O2/ -flto mudando .text) pode voltar a estourar o teto 0x1C000000. Medir o span a cada build (`readelf -lW`).
- **Paridade funcional**: JIT recovery (QA-05) e Transfer Pak (QA-04) indisponíveis no PS4.
- **Pacote de mods**: QA-10 é uma superfície de leitura fora dos limites em arquivos de mod (LOW).

### 7. Recomendações
Ao DEV:
1. Corrigir QA-01: remover `recomp::register_config_path(std::filesystem::path("/app0"))` (main_ps4.cpp:264) ou mover para depois do mount e usar `/app0` apenas para assets. Tornar `initialize_mods()` tolerante (usar overload com `error_code`) e checar retorno de `write_file` em `select_rom` (recomp.cpp:416) e no `ofstream` de save (pi.cpp:430+).
2. Corrigir QA-02: proteger a ponte em pi.cpp com `#if defined(__ORBIS__)` (ou usar `path(u8string)` no desktop), e corrigir a mensagem do commit.
3. Resolver QA-03: commitar ou reverter a mudança de `ps4_game/CMakeLists.txt`; limpar submódulo e arquivos untracked; re-buildar o `ps4_game` completo (link) e registrar o SHA do eboot e o span ELF.
4. Corrigir o comentário/nome do shim (QA-07) e alinhar o stub ao header real (QA-06).
5. Documentar QA-04/QA-05 como lacunas conhecidas ou planejar a paridade (Transfer Pak via adapter; decidir se o JIT tier fica default-off no PS4).
6. Adicionar verificação de limites em mod_symbols (`start <= size` antes de somar, ou `uint64`) — QA-10.

Ao CTO:
- Bloquear a promoção do build até QA-01 ser corrigido e um build limpo do HEAD ser auditado de novo (QA-03).
- Confirmar no console (não verificável aqui): `/app0` é read-only; ordem de logs `[PSR] save data mounted` → `recomp::start` → falha.
- Testes pendentes para o próximo ciclo: build desktop (T-29), teste de persistência de save no PS4 após o fix, re-medição do span ELF do eboot novo.

### 8. Status final

**FAIL**

Motivos: QA-01 (CRITICAL) impede a aprovação. Os testes T-29 e T-30 não foram executados; QA-03 impede a reprodutibilidade do artefato auditado. Os itens validados (T-01 a T-28, exceto os marcados) estão aprovados ou com WARN documentado.
