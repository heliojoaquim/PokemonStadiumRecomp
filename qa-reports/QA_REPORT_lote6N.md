## QA REPORT

### 1. Identificação
- Tarefa: Lote 6.N — unificação de filas rt64 (Orbis) + stdio dup2 + ambiente
- Componente: rt64 (submódulo `lib/rt64`, branch `ps4/orbis-window`, commit `4e8f88d`) e `ps4_game/main_ps4.cpp` (main repo `ps4/phase-5.3`, commit `a8d98a0`)
- Escopo: auditoria ESTÁTICA do diff + código circundante. Sem build, sem execução, sem console.
- Data da auditoria: 2026-11-30

### 2. Resumo executivo
Validei os 7 itens solicitados pelo CTO por leitura direta do código. A lógica da unificação de filas está correta e consistente: a ordem está certa, o `queueCount=1` é tratado pelas filas virtuais via um único `VkQueue` com mutex, nenhum caminho usa índice antigo de COMPUTE/COPY, e todas as barreiras usam `VK_QUEUE_FAMILY_IGNORED`. Threads, `threadsAvailable` e `idleActive` estão isolados em `__ORBIS__` e não afetam o desktop.

Os riscos encontrados não são bloqueantes para o install+run, mas dois deles são relevantes para o objetivo do lote:
- **QA-6N-03 (HIGH, latente, pré-existente)**: `VulkanTexture`/`VulkanBuffer` engolem falha de `vmaCreate*` e deixam o handle `VK_NULL_HANDLE`. Isso é um candidato plausível ao "image NULL" do crash — **não coberto pelo fix de filas**. Se o próximo run crashar do mesmo jeito, esse é o primeiro suspeito.
- **QA-6N-02 (MEDIUM)**: o próprio `main_ps4.cpp:145` documenta que `fprintf`/`fputs` em fd 1/2 deixou o arquivo com 0 bytes "mesmo com _IONBF" — exatamente a mecânica que `init_stdio_ps4` usa. O sucesso da captura de stdio é **não comprovado** e contradito pelo próprio código.

Não executei nenhum teste de runtime; o build do rt64 não foi executado por mim. Portanto nenhum item de execução está marcado como aprovado.

### 3. Arquivos analisados
- `lib/rt64/src/vulkan/rt64_vulkan.cpp` (linhas 331-360, 822-831, 931-935, 2019-2021, 2184-2186, 2583, 2667-2686, 3331-3515, 3700-3839)
- `lib/rt64/src/vulkan/rt64_vulkan.h` (375)
- `lib/rt64/src/common/rt64_thread.cpp` (1-110), `rt64_thread.h`
- `lib/rt64/src/hle/rt64_application.cpp` (322-351, 73-85)
- `lib/rt64/src/hle/rt64_workload_queue.cpp` (272-285, 515-539, 928-935), `rt64_workload_queue.h` (76)
- `lib/rt64/src/render/rt64_raster_shader_cache.cpp` (1-104), `rt64_raster_shader.cpp` (504)
- `lib/rt64/src/render/rt64_texture_cache.cpp` (405-416)
- `lib/rt64/CMakeLists.txt` (26-29)
- `ps4_game/main_ps4.cpp` (1-60, 60-219, 515-574)
- `ps4_game/ps4_thread_wrap.cpp` (140-184)
- `docs/reference/conker-ps4/INDEX.md`, `port_ps4_crashlog.cpp`
- Git: `git log`/`show --stat` de `4e8f88d` e `a8d98a0`; `status` de ambos os repositórios.

### 4. Testes executados

| ID | Teste | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|---|
| T-01 | Ordem do bloco de filas | Confirmar que a remapeação ocorre após os 3 `pickFamilyQueue` | Leitura de 3741-3758 | **APROVADO** | rt64_vulkan.cpp:3741-3743 precedem 3752-3758 |
| T-02 | Semântica de `queueCount=1` | Verificar que filas virtuais não quebram com 1 VkQueue | Leitura de `VulkanQueueFamily::add/remove` e uso de `queues.size()` | **APROVADO** (com ressalva de serialização, QA-6N-08) | rt64_vulkan.cpp:3488-3515; 3781-3783; 3811-3815 |
| T-03 | Índices antigos de família | Procurar uso de índice pré-remap em wait/submit/barreira/pool | grep `queueFamilyIndices`, `familyIndex`, `srcQueueFamilyIndex` | **APROVADO** | 2583, 3337 (leem após remap); 2667-2686 usam `VK_QUEUE_FAMILY_IGNORED`; present em 2019/2184-2185 usa DIRECT |
| T-04 | Sincronização de `VkQueue` | Todo `vkQueue*` sob o mutex da fila compartilhada | grep `vkQueue` | **APROVADO** | 2184-2185 e 3406-3407 sob `scoped_lock(*queue->mutex)`; sem `vkQueueWaitIdle`/`BindSparse` |
| T-05 | Guard de plataforma | Confirmar que `__ORBIS__` é o macro usado pelo rt64 e pelo build | grep `__ORBIS__` em `lib/rt64/src` (≈200 ocorrências) e CMake | **APROVADO** | CMakeLists.txt:26-29 (`RT64_ORBIS_WINDOW_VULKAN`, macros vindos do toolchain) |
| T-06 | `threadsAvailable` | Verificar consumidores e a conta de threads | Leitura de application.cpp:322-351 | **APROVADO** | raster = 7/2 = **3** compiladores; ubershader = 7−2 = **5** workers; textura = 7/4 = **1** |
| T-07 | Prioridades: quem chama Idle/Lowest/Low/High | Confirmar que a afinidade 0x70 só atinge threads específicas | grep `setCurrentThreadPriority` | **APROVADO** | Idle: só `raster_shader_cache.cpp:34` (3 compiladores); Low: `texture_cache.cpp:411`; High: `workload_queue.cpp:934`. A chamada é em `pthread_self()` — escopo por thread |
| T-08 | Interação com trampolim de afinidade | Ordem entre `thread_entry` (0x7F) e o pin 0x70 | Leitura de ps4_thread_wrap.cpp:157-177 | **APROVADO** | o trampolim roda antes do corpo; o pin 0x70 ocorre em `loop()`, posterior |
| T-09 | `idleActive=false` só no Orbis | Verificar que o desktop mantém comportamento | Leitura de workload_queue.cpp:272-285 | **APROVADO** | `#if defined(__ORBIS__)` isola; `else` mantém `userConfig.idleWorkActive` |
| T-10 | Ordem de stdio/gate/crash | `init_stdio_ps4` primeiro, depois `file_log_init`, depois handler | Leitura de main_ps4.cpp:527-535 | **APROVADO** | 531 → 532 → 534 |
| T-11 | Robustez de `init_stdio_ps4` a fd 0/1/2 | Caso em que `open()` devolve 1 ou 2 | Análise de código (sem execução) | **REPROVADO** | main_ps4.cpp:110-115: `dup2(fd,1); dup2(fd,2); close(fd);` sem guarda. Versão anterior tinha a guarda (comentário 94-100) |
| T-12 | Statics latentes (item 6) | Verificar statics non-const com inicialização dinâmica no código novo e existente | grep `static` em rt64_vulkan.cpp e workload_queue.cpp | **INCONCLUSIVO** para o `.obj` (30/6 guards não reproduzidos); **APROVADO** para o código-fonte | Ver QA-6N-09 |
| T-13 | Desktop intocado | Nada fora de `__ORBIS__` no diff; CMake não alterado | `git show --stat` de 4e8f88d e a8d98a0; `diff` de CMakeLists | **APROVADO** | 4e8f88d: 4 arquivos (thread, application, workload, vulkan); a8d98a0: só main_ps4.cpp; diff de CMake vazio |
| T-14 | Reprodutibilidade do pin do submódulo | O repo principal pina o commit do rt64? | `git ls-tree HEAD lib`; `.gitignore` | **REPROVADO** | `lib/` aparece em `.gitignore:90`; `ls-tree HEAD lib` vazio — o pin não existe no repo principal |
| T-15 | Build do rt64 / ORBIS | Compilar e rodar testes unitários | **NÃO EXECUTADO** (sem toolchain PS4 neste ambiente; instrução: não instalar dependências) | **BLOQUEADO** para build | — |
| T-16 | Execução no console / hardware | Verificar boot, captura de stdio, ausência do SEGV | **NÃO EXECUTADO** (instrução: não executar no console) | **PENDENTE** | — |

### 5. Problemas encontrados

**QA-6N-01 — MEDIUM — Regressão de robustez em `init_stdio_ps4`**
- Descrição: a versão anterior (documentada em `main_ps4.cpp:94-100`) tratava o caso em que `open()` devolve um fd já em 0/1/2. A versão nova não trata: se o fd 1 estiver fechado no boot, `open()` o devolve; `dup2(1,2)` e `close(1)` fecham o stdout original.
- Arquivo/linha: `ps4_game/main_ps4.cpp:109-118`.
- Como reproduzir: análise de código; cenário de boot com fd 1 (ou 2) fechado.
- Esperado: stdout/stderr preservados e redirecionados para `/data/psr_stdio.log`.
- Observado (por leitura): `close(fd)` pode fechar o próprio fd 1/2 alvo.

**QA-6N-02 — MEDIUM — Eficácia da captura de stdio não comprovada e contradita pelo próprio código**
- Descrição: `init_stdio_ps4` depende de `fprintf`/`fputs` escreverem em fd 1/2 redirecionado. O comentário de `raw_write_all` (`main_ps4.cpp:143-145`) afirma que "fprintf/fputs em fd 1/2 deixam o arquivo com 0 bytes mesmo com _IONBF". A mesma mecânica é usada agora. O comentário de `main_ps4.cpp:87-89` diz que o freopen falhou; a hipótese de que dup2 corrige não tem evidência de hardware no repositório. O `docs/reference/conker-ps4/INDEX.md:29` diz apenas que "stdio silenciosamente não entrega" e que o Conker usa `write()` cru.
- Arquivo/linha: `main_ps4.cpp:109-118`, `:145`, `:533`.
- Como reproduzir: após o run, abrir `/data/psr_stdio.log` e procurar `=== psr stdio capture alive`. Se 0 bytes, a hipótese falhou.
- Esperado: a linha de self-test em `psr_stdio.log`.
- Observado: não verificável nesta auditoria. Risco de repetir o 0-bytes das runs anteriores.
- Observação: o crash handler usa `raw_write_all` para fd 2 (linha 174), então a evidência de crash **deve** chegar ao arquivo, mesmo que o stdio não chegue.

**QA-6N-03 — HIGH (latente, pré-existente, não introduzido pelo lote) — Falhas de criação de imagem/buffer são silenciosas e deixam handle NULL**
- Descrição: `VulkanTexture` (ctor de criação) faz `if (res != VK_SUCCESS) { fprintf(stderr, ...); return; }` com `vk` ainda `VK_NULL_HANDLE`. O mesmo em `VulkanBuffer`. O objeto é devolvido ao chamador como válido. Um `VkImage` NULL chegando a `CmdPipelineBarrier` produz exatamente a cadeia do crash (radv_barrier → NULL image). O `fprintf(stderr)` vai para o nada no console (ver QA-6N-02).
- Arquivo/linha: `lib/rt64/src/vulkan/rt64_vulkan.cpp:931-935` (imagem); `:822-828` (buffer).
- Como reproduzir: forçar falha de `vmaCreateImage` (ex.: limite de memória / alocação dedicada) e observar barreira com imagem NULL.
- Esperado: falha propagada/abortada com mensagem em `gate_log` (ou o objeto marcado inválido e a barreira ignorada com log).
- Observado (por leitura): falha silenciosa; nenhum caminho de erro propaga para o chamador.
- Relevância: a stack do run #14 inclui `AllocateDedicatedMemoryPage` + `malloc` — compatível com falha de alocação, não só com o problema de filas. **A hipótese de fila (DEV) não cobre este caminho.**

**QA-6N-04 — LOW — Rastreabilidade do commit: referência Conker citada incorretamente**
- Descrição: a mensagem de `a8d98a0` cita `docs/reference/conker-ps4/port_ps4_crashlog.cpp` como "Conker-PS4 pattern" para o recipe dup2. Esse arquivo usa `open`/`write` cru e **não contém** dup2 nem stdio. Além disso, `patches/plume-ps4.patch` e `patches/rt64-ps4.patch` (referenciados em `INDEX.md:21`) não estão no repo: a unificação de filas foi reconstruída a partir de resumo, não comparada com o patch original.
- Arquivo/linha: commit `a8d98a0` (mensagem); `docs/reference/conker-ps4/INDEX.md:21`.
- Esperado: citação verificável. Observado: citação não corresponde ao conteúdo.
- Nota: "WSI derruba semáforos" é sustentado apenas por `INDEX.md:21` (resumo), não pelo patch. `DEVELOPMENT.md` citado pelo DEV não existe em `docs/`.

**QA-6N-05 — MEDIUM — Estado do submódulo não reproduzível pelo repo principal**
- Descrição: `lib/` está em `.gitignore` (linha 90) e `git ls-tree HEAD lib` é vazio. O commit `a8d98a0` não pina `rt64@4e8f88d`. Além disso, a árvore de trabalho de `lib/rt64` tem mudanças só de modo (100755→100644) em `src/hle/rt64_application_window.cpp`, `src/rhi/rt64_render_interface_types.h` e `src/contrib/metal-cpp/SingleHeader/MakeSingleHeader.py` (0 linhas de conteúdo alteradas). Há ainda muitos `m` (submódulos sujos) em `src/contrib/*`.
- Arquivo/linha: `.gitignore:90`; `lib/rt64` (git status).
- Como reproduzir: `git -C lib/rt64 status`; `git ls-tree HEAD lib`.
- Esperado: pin de submódulo rastreado no repo principal. Observado: ausente.
- Impacto: o build do console pode não corresponder ao commit `4e8f88d` que está sendo auditado.

**QA-6N-06 — LOW — Comentário obsoleto no crash handler**
- Descrição: `main_ps4.cpp:159` diz "fd 2 -> /data/psr_stderr.log (dup2 feito em main)". O arquivo atual é `/data/psr_stdio.log`.
- Arquivo/linha: `ps4_game/main_ps4.cpp:159`.

**QA-6N-07 — LOW — Evidência `psr_stdio.log` não coletada pelas ferramentas existentes**
- Descrição: `_fetch_console_log.ps1` puxa apenas `/data/gate_log.txt`. Não há script que puxe `/data/psr_stdio.log`.
- Arquivo/linha: `_fetch_console_log.ps1:35`.
- Impacto: mesmo que o stdio funcione (QA-6N-02), a evidência fica de fora do fluxo padrão.

**QA-6N-08 — INFO — Serialização de submits (efeito esperado de `queueCount=1`)**
- Descrição: DIRECT, COMPUTE e COPY agora compartilham um único `VkQueue` e um único mutex. Submissões de upload/cópia e de render se serializam. Desempenho pode cair; não há deadlock (nenhuma espera de fence sob o mutex).
- Arquivo/linha: `rt64_vulkan.cpp:3406-3407`, `3494-3508`.

**QA-6N-09 — INFO (residual P-01) — Statics com guard: não introduzidos, atribuição imprecisa**
- Descrição: o diff de 4e8f88d não adiciona nenhum static (verificado por leitura dos 4 hunks). Os statics function-local não-const no caminho de workload são: `s_fblog` (`workload_queue.cpp:525`), e `s_m`/`s_seen` (527-528) — esses últimos só são inicializados se `RT64_FB_LOG` estiver setado (`getenv`), o que não ocorre no console. `s_fblog` é inicializado na primeira passagem da thread de workload (uma thread). Em `rt64_vulkan.cpp`, os statics são namespace-scope (inicializados antes de `main`) ou `static const` constantes. O `thread_local geometryPrimitiveCounts` (`rt64_vulkan.cpp:3950`) é do caminho RT (`setBottomLevelASBuildInfo`), e `thread_local` não usa o mesmo guard de static local. **A atribuição "30/6 guards = setBottomLevelASBuildInfo/threadRenderFrame" do DEV não pôde ser confirmada pelo código-fonte; os `.obj` não foram inspecionados.**
- Veredicto: aceitável para seguir. Não é regressão deste lote. Não bloqueia.

**QA-6N-10 — INFO — Prioridade alta no render/present**
- Descrição: `renderThreadLoop` vai a prioridade 660 (High), acima de Normal (700) — pode preemptar threads do emulador/jogo. É o mapeamento do Conker; monitorar no run.
- Arquivo/linha: `rt64_workload_queue.cpp:934`; `rt64_thread.cpp:91-93`.

**QA-6N-11 — INFO — `threadsAvailable=7` depende do SFO**
- Descrição: se o SFO conceder 6 núcleos (cenário "creator_affinity=0x3F" citado em `ps4_thread_wrap.cpp:150`), `threadsAvailable=7` superestima os núcleos (overcommit). O fallback do trampolim só re-aplica a máscara real (linhas 167-175), não corrige o `threadsAvailable`.
- Arquivo/linha: `rt64_application.cpp:80`; `ps4_thread_wrap.cpp:157-177`.

### 6. Riscos identificados
1. **Causa-raiz não comprovada (ALTO)**: a hipótese de fila (WSI derruba semáforos → NULL image) é plausível e reproduz a documentação de referência (`INDEX.md:21`), mas não há evidência de hardware neste lote. O caminho de falha silenciosa de criação (QA-6N-03) é uma causa alternativa com a mesma assinatura. O próximo run pode crashar de novo sem diagnóstico se o stdio não funcionar (QA-6N-02).
2. **Diagnóstico cego (MÉDIO)**: se `psr_stdio.log` ficar em 0 bytes, o próximo SEGV volta a ser "signal=11 + endereço" sem a mensagem do radv/rt64. O único canal garantido é o `write()` cru do crash handler.
3. **Reprodutibilidade (MÉDIO)**: sem pin de submódulo no repo principal, o binário do console pode não corresponder ao `4e8f88d` auditado (QA-6N-05).
4. **Desempenho (BAIXO/INFO)**: serialização de submits (QA-6N-08); prioridade alta do render (QA-6N-10).
5. **Robustez de stdio (MÉDIO)**: fd 0/1/2 sem guarda (QA-6N-01).

### 7. Recomendações

**Ao DEV (antes do install+run, recomendado mas não bloqueante):**
1. Restaurar a guarda de fd 0/1/2 em `init_stdio_ps4`: garantir que o fd temporário seja > 2 antes do dup2 e só fechar se for > 2 (QA-6N-01).
2. Tornar a falha de `vmaCreateImage`/`vmaCreateBuffer` **observável** pelo canal que sobrevive (`file_log`/`gate_log`, ou `raw write` a fd 2) e, idealmente, não devolver handle NULL silenciosamente (QA-6N-03). Isso transforma o próximo crash em diagnóstico.
3. Corrigir o comentário de `main_ps4.cpp:159` (QA-6N-06) e a citação da referência no commit (QA-6N-04).
4. Commitar o pin do submódulo rt64 no repo principal ou registrar explicitamente `rt64@4e8f88d` no commit/relatório; limpar o modo 100755→100644 (QA-6N-05).
5. Incluir `/data/psr_stdio.log` em `_fetch_console_log.ps1` (QA-6N-07).

**Ao CTO:**
1. Tratar QA-6N-03 como o principal suspeito alternativo ao crash; não considerar o fix de filas como comprovado até que o run confirme.
2. Exigir que o primeiro run registre a linha de self-test `=== psr stdio capture alive` e o `=== CRASH:` do handler; se o stdio falhar, a evidência de radv virá só de `gate_log`.
3. Se o run não crashar mais: monitorar fps e contenção de submits (QA-6N-08, QA-6N-10).
4. Para comprovar "unificação idêntica ao Conker", obter `patches/plume-ps4.patch` e `patches/rt64-ps4.patch` e comparar linha a linha (QA-6N-04). Hoje a comparação é só com o resumo.

**Validação pendente (não executada):**
- Build ORBIS do rt64 e do `ps4_game` (T-15).
- Run no console (T-16) — requisito obrigatório antes de qualquer PASS final.

### 8. Status final

**PASS WITH WARNINGS** — apenas para a auditoria **estática** do diff.

Justificativa: os itens 1–4 e 7 (fila, threads, idleActive, desktop) estão corretos por inspeção. Não há falha confirmada de CRITICAL ou HIGH **introduzida** pelo lote. O item 5 (stdio) tem MEDIUM confirmado (QA-6N-01) e risco de eficácia não comprovado (QA-6N-02). O item 6 é residual aceitável. Há um HIGH latente (QA-6N-03) pré-existente que não foi tratado pelo lote.

**Recomendação: SEGUIR para install+run**, com as seguintes condições:
- Aceitar como risco conhecido QA-6N-02 e QA-6N-03, **ou** aplicar as recomendações 1 e 2 do DEV antes do run (preferível: custam um run se falharem).
- Registrar em `gate_log` o resultado da linha de self-test do stdio.
- A aprovação final (PASS) **depende** do run no console (T-16) e do build ORBIS (T-15), ambos pendentes e não executados nesta auditoria.

Ressalvas de honestidade: nenhum teste de runtime foi executado; nenhum resultado foi inventado. Os itens "dup3 é STUB no PS4" e "WSI derruba semáforos" não foram verificados contra fonte primária (o patch não está no repo).
