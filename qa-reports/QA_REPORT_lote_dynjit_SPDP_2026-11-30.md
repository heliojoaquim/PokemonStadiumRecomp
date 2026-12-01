## QA REPORT

### 1. Identificação
- Tarefa: Auditoria com mandato completo — (FRENTE 1) commits desde a última auditoria completa, comparados com a referência Conker-PS4; (FRENTE 2) análise estática do ciclo SP/DP (estado atual, anterior à entrega da instrumentação do DEV).
- Componente: PAI `ps4_game/` + submódulos `lib/N64ModernRuntime` (branch `ps4/platform-adapters`, HEAD `53c67b7`) e `lib/rt64` (branch `ps4/orbis-window`, HEAD `51f213c`); PAI em `ps4/phase-5.3` (HEAD `3a66374`).
- Escopo: commits `2bf17b4`, `6e57ce6`, `d24f4bf`, `e2e8077`, `1f5614e`, `53c67b7` (N64ModernRuntime); `3a66374` (PAI); `51f213c`, `90f539d` (rt64). Caminho SP/DP: `ultramodern/src/events.cpp`, `ultramodern/src/rsp.cpp`, `librecomp/src/rsp.cpp`, `ultramodern/src/mesgqueue.cpp`, `ultramodern/src/threads.cpp`, `ultramodern/src/scheduler_tick.cpp`.
- Data da auditoria: 2026-11-30.
- Modo: somente leitura sobre a produção. Nenhum código alterado; nada executado no console; nenhum `find /`. Único escrito: este relatório e arquivos `qa-reports/tmp_*` (diffs de evidência).

### 2. Resumo executivo

**O que foi validado:** leitura estática de todos os commits listados, comparação item a item com a referência Conker (`docs/reference/conker-ps4/` + fontes buscadas em `iHaiDeeZ/Conker-PS4` e o `events.cpp` da revisão-base `cdf5abbd`, ver §3), e análise do caminho SP/DP.

**O que NÃO foi validado:** nenhum build ORBIS, nenhum teste dinâmico, nenhuma execução em hardware. Todos os resultados abaixo são inspeção de código. Nada aqui é prova de funcionamento.

**Veredito por commit (Frente 1):**

| Commit | Veredicto | Motivo resumido |
|---|---|---|
| `2bf17b4` dynjit watchdog/invalidação/janela | **PARCIAL / FAIL nos pontos de SEH e DYN-02** | Watchdog implementado. SEH prometida não existe no ORBIS. Invalidação só cobre o início da função e só o DMA ROM→RDRAM. |
| `6e57ce6` dump + dynjit | Não reauditado integralmente (carry-over) | Escopo inclui `audio.cpp` não auditado (DYN-07, ainda aberto). Ver `dynjit-audit-QA-REPORT.md`. |
| `d24f4bf` remoção do waiter-bomba | **FAIL (HIGH)** | Entrega com todos os guests parkados cai para 1 mensagem / 50 ms. A premissa "coalescing absorve a latência" é falsa. Candidato principal ao gargalo SP/DP. |
| `e2e8077` perf log | PASS WITH WARNINGS | Linha `[perf]` via `psr_trace_now` (sem budget). Ressalvas de leitura não sincronizada e de truncamento. |
| `1f5614e` hot cache self-heal | PASS WITH WARNINGS | Invalidação por geração correta para `func_map_erase_addr`. Bypass direto em `recomp_dynjit_invalidate` (não explorável hoje). |
| `53c67b7` fragmento sintético | PASS WITH WARNINGS (não executado) | Caminho coerente e fail-closed na leitura. Sem prova de execução. |
| `3a66374` (PAI) clock TSC | **PASS** | Fiel ao Conker (32.32, `__uint128`, anchor). Melhorias: sem guard, anchor sem retry. Divergência: sem sanity de frequência. |
| `3a66374` (PAI) crash handler | PASS WITH WARNINGS (com lacuna relevante) | `_exit` ocorre após o dump, como no Conker. Faltam `sigaltstack`/`SA_ONSTACK` por thread e a salvaguarda de timer pós-dump. |
| `51f213c` (rt64) medição do ubershader | PASS WITH WARNINGS | Mesma medição do Conker, com canal de log melhor (o `fprintf` do Conker não entrega no console). |
| `90f539d` (rt64) pipeline cache + timing | PASS WITH WARNINGS | Cache no mesmo nível do Conker (device). Política de salvamento equivalente. Ressalvas: salvamento via stdio, caminho fixo, sincronização a confirmar. |

**Frente 2 (SP/DP), conclusão estática:** a cadeia de entrega (SP/DP → fila externa → pump) está estruturalmente conectada. A hipótese mais forte para o gargalo é de **vazão**, não de perda: com todos os guests parkados, o único dreno da fila externa é o monitor pump, que entrega **uma mensagem a cada 50 ms**. A fila recebe ~120 msgs/s (VI + AI por retrace). Isso limita a ~20 passos de jogo por segundo e, como cada passo de jogo consome 2–3 mensagens (VI/SP/DP), a ~7–10 passos/s, o que coincide com os 3–10 DL/s observados. Hipótese, não confirmada. Ver §5 e §4.2 para o discriminador que o DEV deve medir.

**Status geral do lote: FAIL.** Motivo: `d24f4bf` (HIGH, provável causa do gargalo) e `2bf17b4` (HIGH: SEH prometida ausente; DYN-02 parcial).

### 3. Arquivos analisados

**Produção (PAI):**
- `ps4_game/ps4_clock_wrap.cpp` (80 linhas, inteiro)
- `ps4_game/main_ps4.cpp` (crash handler 196–352; terminate 560–592; `load_psr_flags` 594–657; `main` 659+)
- `ps4_game/ps4_thread_wrap.cpp` (141–180 `thread_entry`; sem sigaltstack)
- `ps4_game/CMakeLists.txt` (118–121 fonte; 189 `--wrap=clock_gettime`)
- `src/main/rsp_aspmain_hook.cpp` (136–189 `aspmain_pre_task`; 375–377 registro)

**Submódulo N64ModernRuntime (HEAD 53c67b7; `git status` dos fontes limpo):**
- `librecomp/src/overlays.cpp` (interior/dynjit 318–361 hot cache; 3964–4112 `jit_compile_seh`/`jit_compile_function`; 4220–4320 janela, track, invalidação; 4454–4457 caminho do fragmento; 2698–2702 `g_jit_entries`)
- `librecomp/src/pi.cpp` (623–652 `do_dma`; 626–639 ramo ROM→RDRAM e chamada do invalidate)
- `librecomp/src/rsp.cpp` (164–178 `run_pre_task_hook`; 378–544 `run_task`)
- `ultramodern/src/events.cpp` (77–163 `events_context`; 185–205 `osSetEventMesg`; 928–972 VI/AI tick; 1044–1134 `sp_complete`/`dp_complete`/`task_thread_func`; 1168–1302 `gfx_thread_func`; 1468–1504 `submit_rsp_task`; 212–218 `ultramodern_get_event_queues`)
- `ultramodern/src/mesgqueue.cpp` (288–358 fila externa e `post_rcp_event`; 377–401 `deliver_or_requeue`; 403–480 `dequeue_external_messages`; 496–537 `wait_for_external_message*`; 590–707 `do_send`; 709–751 `do_recv`; 753–779 `osSendMesg`)
- `ultramodern/src/threads.cpp` (180–251 monitor pump; 478–507 `wait_for_resumed`; 552–591 ramo "todos parkados")
- `ultramodern/src/scheduler_tick.cpp` (68 `kMonitorIntervalMs=50`; 147 sleep; 186–196 PC line e pump; 315–327 e 344 drenos do jogo)
- `ultramodern/src/rsp.cpp` (19–46 `run_task`)
- `ultramodern/include/ultramodern/ps4_trace.hpp` (37–106 budget, `psr_trace`, `psr_trace_now`)
- `ultramodern/include/ultramodern/ultra64.h` (OS_EVENT_SP=4, OS_EVENT_DP=9)
- `ultra_translation.cpp` (109–111 `osSetEventMesg_recomp`)

**Submódulo rt64 (HEAD 51f213c):**
- `src/vulkan/rt64_vulkan.cpp` (1387, 1612 criação de pipeline com `device->pipelineCache`; 1396, 1621 contadores; 3622 construtor de `VulkanDevice`; 4034 criação do cache; 4320–4389 salvar/parar; 4391 `release`)
- `src/render/rt64_raster_shader.cpp` (`waitForPipelineCreation`, hunk de `51f213c`)
- `src/hle/rt64_workload_queue.cpp`, `src/hle/rt64_present_queue.cpp` (`rt64_present_count`), `src/hle/rt64_application.cpp:80` (`threadsAvailable = 7`)
- Alterações não commitadas em `src/hle/rt64_application_window.cpp` e `src/rhi/rt64_render_interface_types.h`: **somente modo de arquivo (100755→100644) e aviso de CRLF; sem mudança de conteúdo**.

**Referência Conker:**
- `docs/reference/conker-ps4/port_ps4_crashlog.cpp` (local): 51–59 `ps4_install_signal_stack`; 163–223 `crashHandler`; 206–210 timer de 15 s; 212 `ps4_dump_thread_stacks`; 222 `_exit`; 226–249 `terminateHandler`; 251–263 `earlyInit` (sigaltstack na 259; `kSaSiginfo|kSaOnstack` na 262).
- `docs/reference/conker-ps4/INDEX.md` (local).
- `ps4_runtime.cpp` do Conker (buscado em `raw.githubusercontent.com/iHaiDeeZ/Conker-PS4/main/port/ps4_runtime.cpp`; **branch main, não fixado**). Trecho do clock em `__wrap_clock_gettime`.
- `patches/rt64-ps4.patch`, `patches/plume-ps4.patch`, `patches/n64modernruntime-ps4.patch`, `patches/BASE.txt` (buscados em `main`). `BASE.txt` fixa: N64ModernRuntime `cdf5abbd5026fef5c364c676e4667c45e42b6863`; rt64 `43373749…` (checkout `7e46a1d`); plume `d890ac8`.
- `events.cpp` em `mstan/N64ModernRuntime@cdf5abbd5026fef5c364c676e4667c45e42b6863` (buscado por raw, **revisão fixada**). Esta revisão **não existe no submódulo local** (`git cat-file` falhou), mas está no remoto `origin` do próprio submódulo.

**Evidências temporárias gravadas (qa-reports/):** `tmp_stat_<hash>.txt` e `tmp_diff_<hash>.diff` para `2bf17b4, 6e57ce6, d24f4bf, e2e8077, 1f5614e, 53c67b7`; `tmp_rt64_stat_*.txt` e `tmp_rt64_diff_*.diff` para `51f213c, 90f539d`; `tmp_pai_3a66374.diff`.

**Ambiente:** o `pwsh` do shell falhou de forma intermitente ao iniciar (`Acesso negado`); os git foram executados com `-c safe.directory=*` (somente leitura, sem alterar configuração). Os comandos git de leitura não modificaram nenhum repositório.

### 4. Testes executados

Legenda: APROVADO / REPROVADO / NÃO EXECUTADO / BLOQUEADO / INCONCLUSIVO. **Nenhum teste dinâmico foi executado.** Todos são inspeção estática.

#### 4.1 Frente 1 — comparação com a referência Conker, commit a commit

**T-1 `3a66374` (PAI) — clock TSC, comparação item a item com `ps4_runtime.cpp` do Conker**
- Objetivo: confirmar fidelidade do `__wrap_clock_gettime`.
- Procedimento: comparar `ps4_clock_wrap.cpp:34–80` com `__wrap_clock_gettime` do Conker.
- Resultado: **APROVADO, com uma divergência de robustez.**

| Item | Conker (`ps4_runtime.cpp`) | Nosso (`ps4_clock_wrap.cpp`) | Veredito |
|---|---|---|---|
| Fator de escala 32.32 | `(1000000000ull << 32) / freq` | `(1000000000ull << 32) / freq` (linha 60) | Idêntico |
| Produto 128 bits | `(unsigned __int128)ticks * mult >> 32` | `((__uint128_t)delta * g_ns_per_tsc_q32) >> 32` (linha 75) | Idêntico |
| Anchor (ordem) | freq → clock → rdtsc, numa lambda `static` | clock (47) → rdtsc (52) → freq (53), em estado constant-init | Nosso é mais justo (TSC logo após o clock). Sem guard. |
| Guard de inicialização | `static` local com lambda (guard `__cxa_guard_*`) | Nenhum (`anchor_once` com CAS) | **Melhor que o Conker**: o `INDEX.md` fato 2 registra que o guard aborta no PS4 |
| Falha do anchor | `ok=false` → tenta de novo a cada chamada | `-1` permanente → relógio do kernel | Diferente. Nosso é mais barato, mas não se recupera de falha transitória. |
| Sanity da frequência | `freq < 1000000` → fallback | só `freq == 0` (linha 54) | **Divergência**: freq pequena e não nula gera multiplicador enorme. LOW. |
| Concorrência durante anchor | (não aplicável) | outras threads usam o kernel por um instante | Nova, INFO: pequeno salto possível entre fontes. |
| Contador de leituras | `ps4_clock_reads` | nenhum | INFO |

- Evidência: `ps4_clock_wrap.cpp:34–80`, `CMakeLists.txt:121,189`; trecho do Conker em `raw…/port/ps4_runtime.cpp`.

**T-2 `3a66374` (PAI) — crash handler: ordem dump → `_exit`, e salvaguardas**
- Objetivo: confirmar que o dump completo ocorre antes do `_exit`, e comparar com o Conker.
- Procedimento: ler `main_ps4.cpp:266–352`; comparar com `port_ps4_crashlog.cpp:163–223, 251–263`.
- Resultado: **APROVADO na ordem; REPROVADO em duas salvaguardas do Conker.**
  - Ordem: gate_log + psr_trace + ring + 256 palavras da pilha + `fsync`, depois `_exit(128+sig)` (`main_ps4.cpp:296–339`). Igual ao Conker (`:222`).
  - Re-entrância: `g_crash_in_handler` (267–270) corresponde ao `s_depth` do Conker.
  - `psr_trace_now` não aloca nem trava (buffer em pilha + `open/write/close`, `ps4_trace.hpp:91–106`): seguro no handler.
  - **Reprovado — sem `sigaltstack` e sem `SA_ONSTACK`:** `install_crash_handlers` usa só `SA_SIGINFO` (`main_ps4.cpp:346`). `ps4_thread_wrap.cpp` não instala pilha de sinal por thread (grep em todo o repositório: nenhuma ocorrência de `sigaltstack|SA_ONSTACK|install_signal_stack` fora do docs/reference). O Conker faz isso em duas partes: `earlyInit` para a thread principal (`port_ps4_crashlog.cpp:259`, com `kSaOnstack` em `:262`) e `ps4_thread_entry` para cada thread (`ps4_runtime.cpp`, buscado no `main`; não está no `docs/reference`). Consequência: estouro de pilha → o handler não roda → sem dump (o Conker documenta esse caso como CE-34878-0).
  - **Reprovado — sem timer de segurança pós-dump:** o Conker mata o processo com `_exit(126)` após 15 s (`port_ps4_crashlog.cpp:206–210`). Nosso handler não tem esse limite: se `fsync` ou a escrita travarem, o processo fica pendurado.
  - Lacuna menor: nosso handler não despeja a pilha de todas as threads (`ps4_dump_thread_stacks`, Conker `:212`) e lê 256 palavras sem `readable()` (`main_ps4.cpp:314–319`). Um fault ali reentra o handler e termina com dump parcial.
- Evidência: `main_ps4.cpp:266–352`; `ps4_thread_wrap.cpp:141–180`; `port_ps4_crashlog.cpp:51–59, 163–263`.

**T-3 `90f539d` (rt64) — cache de pipeline: nível e política, contra `plume-ps4.patch`**
- Objetivo: verificar se o cache está no nível certo do `VulkanDevice` e se a política de salvar e carregar é equivalente.
- Procedimento: ler `rt64_vulkan.cpp` 3622–4045 (construtor), 4320–4389 (salvar/parar), 4391 (release); conferir os pontos de criação; comparar com `plume_vulkan.cpp` do patch do Conker.
- Resultado: **APROVADO (nível e política equivalentes); com ressalvas.**
  - Nível: o cache é criado no construtor de `VulkanDevice` (`:4034`), e todas as criações usam `device->pipelineCache` (`:1387` compute, `:1612` graphics). Idêntico ao Conker (`plume_vulkan.cpp`: carga no construtor de `VulkanDevice`; `vkCreate*Pipelines(device->pipelineCache)` nas duas criações).
  - Política: salvamento a cada 20 s, só quando surgem pipelines (`:4357–4376`, contador `pipelineCacheCreates` em `:1396` e `:1621`); escrita em `.part` + `rename` (`:4336–4353`); salvamento final no release (`:4378–4388`, `:4391`). Igual ao Conker (`ps4SaveCacheLocked`, `ps4CloseCache`).
  - Ressalva A (MEDIUM, a verificar): o salvamento (`:4336–4351`) ainda usa `fopen/fwrite/rename` (stdio). O próprio commit diz que o stdio "nunca entregou" no carregamento e o trocou por POSIX. Conferir o tamanho de `pipelines.bin` no console.
  - Ressalva B (LOW): caminho fixo `/data/pokestadium` (bloco de carga `:3967–4045`, salvamento `:4336`) em vez de `ps4_data_dir()` (Conker usa `ps4_data_dir()`).
  - Ressalva C (INFO, a verificar na especificação Vulkan): o saver lê o cache (`vkGetPipelineCacheData`) em outra thread enquanto as criações usam o mesmo handle. O Conker tem o mesmo padrão. Confirmar se `pipelineCache` é *externally synchronized* nesses comandos.
  - Ressalva D (não auditado): a fila única (`queueCount=1` no Conker) não foi comparada.
- Evidência: `rt64_vulkan.cpp` citado; `plume-ps4.patch` (hunks `plume_vulkan.cpp`, `ps4OpenCache`, `ps4SaveCacheLocked`).

**T-4 `51f213c` (rt64) — medição do ubershader, contra `rt64-ps4.patch`**
- Objetivo: verificar se a medição é fiel e entrega no console.
- Procedimento: ler o hunk de `waitForPipelineCreation`; comparar com o `rt64-ps4.patch` do Conker (`src/render/rt64_raster_shader.cpp`).
- Resultado: **APROVADO.** Mesma medição (`steady_clock` em torno do `join`). O Conker usa `fprintf(stdout, …)`, que o `INDEX.md` (fato 3) documenta como não entregue no console. O nosso usa `rt64_trace_line` (canal duplo, `gate_log` + `psr_boot_trace.log`). Melhoria. Sem novo guard (o commit diz que as três estáticas já existiam; não verifiquei).
- Evidência: hunk de `51f213c`; `rt64-ps4.patch` (`rt64_raster_shader.cpp`).

**T-5 `90f539d` (rt64) — timing por fase do frame, contra o Conker**
- Objetivo: verificar se as medições do frame não alteram o fluxo.
- Procedimento: ler os hunks de `rt64_workload_queue.cpp`.
- Resultado: **APROVADO.** Só leituras de relógio e atômicos; o fluxo não muda. Conceitualmente equivalente às `RT64_PS4_PART`/`ps4_perf_*` do Conker. Ressalva: 5 leituras de relógio por frame (custo baixo com TSC).

**T-6 `2bf17b4` — ressalvas do `dynjit-audit-QA-REPORT.md` (DYN-01…DYN-09)**
- Objetivo: verificar se cada ressalva prometida foi implementada.
- Procedimento: ler `overlays.cpp` 3964–4114 e 4220–4320; `pi.cpp:623–652`; `main_ps4.cpp:594–657`.
- Resultado, por ressalva:

| Ressalva | Estado no código | Veredito |
|---|---|---|
| DYN-01 watchdog 2 s no ORBIS | `jit_compile_function` espera com orçamento (`:4078–4081`), `detach()` (`:4085`), registro só do lado do chamador (`:4106–4112`), `register_in_map=false` forçado no worker (`:4041`). `sh` é `shared_ptr` capturado por valor (`:4031`, `:4068`), sem uso após retorno. | **IMPLEMENTADO** |
| DYN-01 SEH no ORBIS | `jit_compile_seh` em `#else` chama `jit_compile_inner` **sem `try`** (`:3979–3982`). O worker (`:4068–4074`) não tem `try`. O comentário (`:3957–3963`) afirma o contrário. | **NÃO IMPLEMENTADO (HIGH)** |
| DYN-02 invalidação | Só no ramo ROM→RDRAM de `do_dma` (`pi.cpp:626–639`). Dentro de `recomp_dynjit_invalidate`, a comparação é só pelo **início** da função (`overlays.cpp:4294`): função iniciada antes de `lo` e que se estende até a faixa escrita não é invalidada. Ring de 256 (`:4268`, `:4274`) descarta silenciosamente após 256 JITs. Escrita de CPU na janela não é coberta. | **PARCIAL (HIGH)** |
| DYN-03 limites | `discover_function_bounds` sem `isValid()`: nada mudou. | **NÃO IMPLEMENTADO** (MEDIUM) |
| DYN-04 janela | `addr_in_dynamic_code_window` = `[0x80400000, 0x80800000)` (`:4233`). | **IMPLEMENTADO** |
| DYN-05 `PSR_DYN_JIT` no console | `load_psr_flags` lê `/data/psr_flags.txt` e chama `setenv` antes de tudo (`main_ps4.cpp:603–662`). | **IMPLEMENTADO** (agora o JIT pode ser desligado sem recompilar) |
| DYN-06 tabelas round-robin | Tabela de falhas de 32 slots (`kDynJitFailedSlots`, logo após `:4233`) e tabela de dump: inalteradas. | **NÃO IMPLEMENTADO** (LOW) |
| DYN-07 escopo (`audio.cpp`) | `2bf17b4` declara que `audio.cpp` não faz parte do diff. Continua aberto em `6e57ce6`. | **Aberto no lote anterior** |

- Divergência do commit com o código: a mensagem diz `do_rom_read` (pi.cpp); o código está em `do_dma` (`pi.cpp:639`). LOW (documentação).
- Evidência: `overlays.cpp` (linhas citadas), `pi.cpp:623–652`, `main_ps4.cpp:603–662`.

**T-7 `2bf17b4`/`6e57ce6` — bypass do hot cache por `func_map.erase` direto (interação com `1f5614e`)**
- Objetivo: verificar se a invalidação do DYN-02 deixa um host obsoleto no cache de self-heal.
- Procedimento: `recomp_dynjit_invalidate` faz `func_map.erase` direto (`overlays.cpp:4296`), sem `func_map_erase_addr` (que incrementa a geração, `:361–370`). Verificar o que `find_resident_enclosing_function` pode devolver como host.
- Resultado: **APROVADO com INFO.** `find_resident_enclosing_function` varre só `loaded_sections` (`overlays.cpp:3674–3703`), ou seja, o host é sempre função de seção estática, nunca função JIT. Não há host obsoleto hoje. Mesmo assim, o bypass deve ser corrigido por consistência (usar `func_map_erase_addr`).

**T-8 `1f5614e` — hot cache do self-heal**
- Objetivo: confirmar invalidação e corretude do hot path.
- Procedimento: ler `overlays.cpp:318–361` (lookup, insert, invalidate), `func_map_erase_addr:361–370`, e o topo do trampolim.
- Resultado: **APROVADO com INFO.**
  - Invalidação por geração em todo `func_map_erase_addr` (choke point): correta.
  - O host em cache é ponteiro para código estático, que vive para sempre: sem uso após liberação.
  - Insert não é atômico como grupo (host/entry/slotgen com `relaxed`, `key` por último). Seguro porque os guests rodam um por vez (baton). Frágil se essa premissa mudar. INFO.
  - O hot path não toma `func_map_mutex` e não passa pelo tracing: métrica a cada 60 mil hits (`psr_trace_now`).

**T-9 `53c67b7` — fragmento sintético (caminho `4454–4468`)**
- Objetivo: verificar que o caminho compila os bytes exatos e cai no self-heal se não for compilável.
- Procedimento: ler o trecho.
- Resultado: **APROVADO na leitura; NÃO EXECUTADO.** Condição de entrada correta (`addr_in_dynamic_code_window && dyn_jit_enabled && !already_failed`). Sucesso → `dyn_jit_track` + execução + `return`. Falha → `mark_failed` + cai no self-heal. Cada chamada bloqueia até 2 s só na primeira compilação (orçamento do watchdog). Herda o risco de DYN-03 (descoberta de corpo a partir de bytes de dados) e a ausência de SEH (R-01).

**T-10 `e2e8077` — linha `[perf]`**
- Objetivo: verificar se a linha de performance não tem efeito colateral e entrega no console.
- Procedimento: ler `scheduler_tick.cpp` (perf) e hunks de `threads.cpp`.
- Resultado: **APROVADO com ressalvas.** Usa `psr_trace_now` (não tem budget). Contadores cumulativos. Ressalvas: `total_vis` é global não atômico lido por outra thread (benigno em x86-64, INFO); `g_switch_count` é `int` com leitura atômica (INFO).

**T-11 `d24f4bf` — remoção do waiter-bomba: vazão da entrega com todos os guests parkados**
- Objetivo: verificar se a entrega continua capaz de acompanhar a taxa de chegada.
- Procedimento: (a) taxa de chegada na fila externa: `events.cpp:936–968` (VI coalescível, AI confiável, por retrace); (b) taxa de drenagem com todos os guests parkados: `threads.cpp:216–251` (uma mensagem por chamada: `:224`), monitor a cada 50 ms (`scheduler_tick.cpp:68, 147, 195–196`); (c) demais drenos: `scheduler_tick.cpp:315–327, 344` (uma por chamada); `mesgqueue.cpp:403–480` (em bloco, só em `osSend/osJam/osRecv`); (d) coalescência: `mesgqueue.cpp:444–456` só descarta quando o destino está cheio; **não há coalescência na fila externa** (`:317`, `:461`).
- Resultado: **REPROVADO (HIGH).**
  - Chegada: VI ~60/s + AI ~60/s (se `ai.mq` registrado) ≈ **120 msgs/s**.
  - Drenagem com todos parkados: **≈20 msgs/s** (1 por tick de 50 ms).
  - Fila cresce ~100 msgs/s enquanto o jogo está parkado. A FIFO faz SP/DP esperarem atrás do backlog.
  - A premissa do commit ("VI coalescing absorbs the <=50 ms latency") é incorreta: a coalescência só descarta ao falhar a entrega no destino cheio, e não reduz a fila externa.
  - Antes de `d24f4bf` (waiter com `wait_for_external_message_timed(100)` sem dormir entre mensagens), a drenagem com todos parkados acompanhava a chegada. `d24f4bf` a limitou a 20/s.
- Evidência: `threads.cpp:216–251, 575–587`; `scheduler_tick.cpp:68, 147, 195–196`; `mesgqueue.cpp:317, 403–480`; `events.cpp:936–968`.

**T-12 `d24f4bf` — preservação do N-01 (release do baton no fim de corpo)**
- Procedimento: ler `threads.cpp:575–577`.
- Resultado: **APROVADO.** `if (self->context == nullptr) { baton_release(); return; }` foi preservado.

**T-13 `d24f4bf` — observabilidade após remover o watchdog**
- Procedimento: comparar o ramo novo (`threads.cpp:579–587`) com o antigo (idle-wait watchdog, census, `no_runnable_throw`) descrito no `QA_lote6M_run_next_thread_wait.md` e `QA_REPORT_…`.
- Resultado: **REPROVADO (MEDIUM).** Um travamento com todos os guests parkados por 44 s não gera mais nenhum dump nem census. O commit trata isso como "idle, not a crash". O sintoma investigado (t1 parada 44 s) é exatamente o caso que o watchdog antigo cobria.

#### 4.2 Frente 2 — ciclo SP/DP (estático, estado atual)

**T-14 Registro: `osSetEventMesg(OS_EVENT_SP/DP)` chega ao `sp_complete`/`dp_complete`?**
- Procedimento: `ultra_translation.cpp:109–111` → `events.cpp:185–205` (grava `sp.mq/msg`, `dp.mq/msg` sob `message_mutex`) → `sp_complete` (`:1044–1063`, lê `sp.mq` sob o mesmo mutex) e `dp_complete` (`:1065–1082`).
- Resultado: **APROVADO (estrutural).** Os registros chegam a `sp_complete`/`dp_complete` desde que `osSetEventMesg` tenha sido chamado antes da primeira conclusão. Não há log do registro, e o caso `mq == NULL` é tratado mal (T-16).

**T-15 Roteamento: `submit_rsp_task` → gfx ou task**
- Procedimento: `events.cpp:1468–1504`.
- Resultado: **APROVADO.** `M_GFXTASK` vai para `action_queue` (`:1490`); os demais, para `sp_task_queue` (`:1501`). `gfx_thread_func` chama `sp_complete` **antes** de `send_dl` (`:1223` → `:1249`) e `dp_complete` **depois** (`:1280`). `task_thread_func` chama `sp_complete` depois de `run_rsp_task_or_warn` (`:1127–1131`), com ou sem sucesso.

**T-16 `mq == NULL` (SP/DP enviados antes de `osSetEventMesg`)**
- Procedimento: `post_rcp_event` (`mesgqueue.cpp:334–358`) → fila externa; `do_send` com `mq_` fora de kseg0 (`:623–625`) retorna `false` com `fprintf` e post-mortem único; `deliver_or_requeue` (`:377–401`) recoloca mensagens confiáveis no fim da fila.
- Resultado: **REPROVADO (MEDIUM, condicional).** Uma mensagem confiável com `mq=0` nunca é entregue e é recolocada a cada tentativa. No pump, cada tentativa ocupa o único slot de 50 ms. O `fprintf` não aparece no console. Só ocorre se houver conclusão antes de `osSetEventMesg`. Não verificado em execução.

**T-17 Entrega: fila externa → `do_send` → acordar o receptor**
- Procedimento: `dequeue_external_messages` (`mesgqueue.cpp:403–480`, `break` em `:461–464`); `do_send` acorda o receptor (`:690–704`) via `schedule_running_thread` (`scheduling.cpp:9`); `do_recv` bloqueante (`:709–751`, `run_next_thread_and_wait` em `:733`).
- Resultado: **APROVADO (estrutural).** Sem perda: mensagens confiáveis são recolocadas. Vazão: ver T-11.

**T-18 Hooks de pre-task (`aspMain`, `gbTower`) podem deixar um task sem completar?**
- Procedimento: `run_pre_task_hook` (`librecomp/src/rsp.cpp:164–178`); registro PS4 só para `aspMain` (`main_ps4.cpp:751` → `rsp_aspmain_hook.cpp:375–377`); `aspmain_pre_task` (`:136–189`).
- Resultado: **APROVADO (não bloqueia a conclusão).**
  - Hooks têm assinatura `void`: não podem pular o ucode. `gbTower` não tem hook registrado no PS4: é no-op.
  - `task_thread_func` e `gfx_thread_func` postam a conclusão **independentemente do resultado** de `run_task`/`send_dl`. Um hook só impede a conclusão se travar ou derrubar o processo.
  - `aspmain_pre_task` lê `data_ptr`/`data_size` da DMEM (`:163–164`), sai cedo se forem zero (`:166–170`), e faz DMA com `data_ptr` **sem validar faixa** (`:180–184`). Se `data_ptr` estiver fora de RDRAM: leitura fora de faixa → crash (não verificado: `dma_rdram_to_dmem_external` não foi lido).
  - Caminhos reais de "não completa": (i) watchdog do ucode, 100M transições de bloco (`librecomp/src/rsp.cpp:512–537`): a thread de task fica presa por tempo desconhecido no console, e as conclusões de áudio atrasam; (ii) `send_dl` bloqueado (`events.cpp:1249`): o DP nunca é postado (o DEV já grava `g_current_dl_*`); (iii) `assert(exit_reason==Broke)` (`librecomp/src/rsp.cpp:539`) é removido em release, mas `return false` segue e `[sptask] run FAILED` é emitido (`ultramodern/src/rsp.cpp:38–44`).

**T-19 Divergência estrutural com `cdf5abbd` (events.cpp de referência)**
- Procedimento: comparar com o `events.cpp` buscado em `mstan/N64ModernRuntime@cdf5abbd`.
- Resultado: estrutura **igual** em: `events_context` com `sp/dp.mq/msg` e `message_mutex`; `sp_complete`/`dp_complete` sob mutex; roteamento; ordem SP→send_dl→DP; `task_thread` completa após `run_task`. **Divergências que podem atrasar ou perder entrega:**

| # | Nosso | Referência `cdf5abbd` | Impacto |
|---|---|---|---|
| D1 | VI `coalescible=true` (`events.cpp:940`) | VI `false` | Descarte só com destino cheio. Mudança deliberada (lost-wakeup de PMS-J). |
| D2 | Entrega com todos parkados: pump 1/50 ms (`threads.cpp:216–251`, `scheduler_tick.cpp:147`) | Referência não tem esse pump. Conker também não mexe no scheduler (`n64modernruntime-ps4.patch`: `threads.cpp` só altera nome/prioridade de thread). | **Principal divergência**: modelo de entrega não validado por nenhuma referência. |
| D3 | `sp_complete` chama `recomp_rsp_mark_sp_task_complete` (`:1046`, `:1067`) | ausente | Efeito colateral de status de RSP: sem efeito de perda identificado. INFO. |
| D4 | Falha de `run_task` não encerra o processo (`:1084–1105`, só `psr_trace`) | `ULTRAMODERN_QUICK_EXIT()` | Mascara ucode ausente. LOW. |
| D5 | `do_send` direto se `is_game_thread()` (`mesgqueue.cpp:335–344`) | ausente | Sem impacto nos hosts. INFO. |
| D6 | `set_dummy_vi` quando `mode==nullptr` (`events.cpp:913`) | `update_vi` retorna cedo | Correção de bug de referência. INFO. |

#### 4.3 Não executados (obrigatórios para PASS)
- Build ORBIS dos arquivos alterados: **NÃO EXECUTADO** (BLOQUEADO para confirmar compilação).
- Execução no console (contagem de `[sched] pc:`, `[vi] monitor pump`, `pending`): **NÃO EXECUTADO** (regra do mandato).
- Teste de regressão desktop com `PSR_DYN_JIT=0/1`: **NÃO EXECUTADO**.
- Teste de sobrescrita de código e de dados-como-código: **NÃO EXISTE** (já apontado em `dynjit-audit-QA-REPORT.md`).

### 5. Problemas encontrados

Severidades segundo a política. IDs novos com prefixo `SPDP-` (Frente 2) e `L1-` (Frente 1). Ressalvas antigas mantêm o ID do relatório anterior.

**L1-01 — SEH no ORBIS não existe (ressalva DYN-01 não implementada)**
- Severidade: **HIGH**
- Arquivo e linha: `librecomp/src/overlays.cpp:3964–3983` (`#else` sem `try`), `:4068–4074` (worker sem `try`); comentário enganoso em `:3957–3963`.
- Como reproduzir: JIT de endereço cuja compilação lance exceção C++ ou falhe com SIGSEGV dentro do worker. Não reproduzido (estático).
- Esperado: exceção capturada, endereço marcado como falha, cai no interp.
- Observado (leitura): exceção não capturada em `std::thread` → `std::terminate` (`main_ps4.cpp:566–592` → `abort` → handler → `_exit`). SIGSEGV → handler → `_exit`. O jogo morre.

**L1-02 — DYN-02 parcial (invalidação incompleta)**
- Severidade: **HIGH**
- Arquivo e linha: `overlays.cpp:4281–4300` (comparação pelo início, `:4294`); `:4268–4276` (ring de 256 sem log, `:4274`); `pi.cpp:626–639` (só ROM→RDRAM).
- Como reproduzir: (a) função JIT em `X` com corpo que se estende a `X+N`; DMA de cópia em `X+k` (`k>0`, `k<N`) → entrada de `func_map` em `X` não é removida → executa código velho. (b) escrita da CPU do jogo na janela (memcpy) → não invalida.
- Esperado: invalidar qualquer função cujo corpo cruze a faixa escrita; invalidar também escritas de CPU ou revalidar por hash.
- Observado (leitura): (a) e (b) não são cobertos; após 256 JITs, novos não são rastreados sem aviso.

**L1-03 — Vazão da entrega com todos os guests parkados (regressão de `d24f4bf`)**
- Severidade: **HIGH** (candidato principal do gargalo SP/DP)
- Arquivo e linha: `ultramodern/src/threads.cpp:216–251` (uma mensagem por tick), `:575–587` (park sem espera); `scheduler_tick.cpp:68, 147, 195–196`; `mesgqueue.cpp:317, 403–480` (sem coalescência); `events.cpp:936–968` (VI + AI por retrace).
- Como reproduzir (discriminador, ver §5.1): com a instrumentação do DEV, em janela de parada, medir (i) ticks do pump por segundo com `pending>0`, (ii) `pending` ao longo do tempo, (iii) tempo de espera de SP/DP desde a postagem.
- Esperado: drenagem acompanha a chegada (~120/s) quando todos parkados; a fila não cresce indefinidamente.
- Observado (leitura): drenagem ≈20/s, fila cresce ≈100/s enquanto parkada; SP/DP esperam atrás do backlog.

**L1-04 — Watchdog de "todos parkados" removido (observabilidade)**
- Severidade: **MEDIUM**
- Arquivo e linha: `threads.cpp:579–587` (ramo novo, sem contagem nem census).
- Esperado: alerta (census + dump não-abortivo) quando todos os guests ficam parkados por mais de N s.
- Observado: nenhum sinal.

**L1-05 — Thread de JIT abandonada continua compilando em paralelo**
- Severidade: **MEDIUM** (não verificado)
- Arquivo e linha: `overlays.cpp:4085` (`detach`), `:4068–4074` (worker chama `jit_compile_inner` sem lock de compilação), `:4106–4112` (registro protegido por `func_map_mutex`, mas o codegen não).
- Como reproduzir: não reproduzido. Hipótese: após um timeout, o worker abandonado e a próxima compilação rodam o live recompiler/libtcc ao mesmo tempo.
- Esperado: um único compilador por vez, ou desligar o JIT após o primeiro estouro de orçamento (fail-closed).
- Observado (leitura): não há serialização do codegen. Thread-safety da cadeia N64Recomp/libtcc **não verificada**.

**L1-06 — Crash handler sem pilha de sinal por thread (lacuna vs Conker)**
- Severidade: **MEDIUM**
- Arquivo e linha: `ps4_game/main_ps4.cpp:342–352` (sem `SA_ONSTACK`); `ps4_game/ps4_thread_wrap.cpp:141–180` (sem `sigaltstack`).
- Esperado: estouro de pilha gera dump (como o Conker, `port_ps4_crashlog.cpp:51–59, 259, 262`).
- Observado: estouro de pilha → handler não roda → sem dump. Não reproduzido.

**L1-07 — Crash handler sem timer de segurança pós-dump**
- Severidade: **MEDIUM**
- Arquivo e linha: `main_ps4.cpp:266–339`. Conker: `port_ps4_crashlog.cpp:206–210`.
- Esperado: limite de tempo para o dump, com `_exit` garantido.
- Observado: `fsync` ou escrita travados deixam o processo pendurado.

**L1-08 — Pilha de todas as threads e `readable()` ausentes no dump**
- Severidade: **LOW**
- Arquivo e linha: `main_ps4.cpp:314–319` (256 palavras sem probe); Conker `port_ps4_crashlog.cpp:212, 163–223`.

**L1-09 — Sem sanity da frequência do TSC no clock**
- Severidade: **LOW**
- Arquivo e linha: `ps4_clock_wrap.cpp:53–60` (só `freq==0`; Conker `ps4_runtime.cpp` usa `freq < 1000000`).

**L1-10 — Mensagem de commit de `2bf17b4` cita `do_rom_read`; o código está em `do_dma`**
- Severidade: **LOW** (documentação). `pi.cpp:639`.

**L1-11 — Pipeline cache: salvamento por stdio e caminho fixo**
- Severidade: **MEDIUM** (a verificar). `rt64_vulkan.cpp:4336–4351` (salvamento em stdio) e bloco de carga `:3967–4045` (caminho fixo). Conferir tamanho de `pipelines.bin` no console; usar `ps4_data_dir()`.

**L1-12 — Prioridades de thread do RT64 sem papel PS4**
- Severidade: **MEDIUM** (perf; não é commit do lote). Em `lib/rt64/src` não há `ps4_thread_role`/`PS4_ROLE` (grep). O Conker mapeia `Thread::setCurrentThreadPriority` para `PS4_ROLE_BACKGROUND` (cores 4–6) nos compiladores de shader e `High` no workload e no present (`rt64-ps4.patch`, `rt64_thread.cpp`). Compiladores de shader podem competir com os cores do jogo (o Conker registra ~0,5 fps antes do ajuste).

**L1-13 — `[perf]` PC line: truncamento com muitas threads (ex-F-05)**
- Severidade: **LOW**. `scheduler_tick.cpp:182–187` (campo de idade adicionado; F-01 e F-02 do relatório anterior estão **resolvidos**: `psr_trace_now` e idade impressa). O buffer de 256 bytes trunca quando há muitas threads.

**SPDP-01 — `mq == NULL` vira mensagem confiável eterna**
- Severidade: **MEDIUM** (condicional)
- Arquivo e linha: `mesgqueue.cpp:623–625` (rejeita `mq_` fora de kseg0, retorna `false`); `:377–393` (reenfileira confiável); `events.cpp:1059, 1078` (postagem com `sp.mq/dp.mq` sem checagem).
- Como reproduzir: conclusão de SP/DP antes de `osSetEventMesg(OS_EVENT_SP/DP)`. Não reproduzido.
- Esperado: descartar após N tentativas com log contado.
- Observado: recoloca no fim da fila a cada drenagem e ocupa o slot do pump.

**SPDP-02 — Conclusões do `sp_complete`/`dp_complete` não são contadas por causa de `mq` (instrumentação)**
- Severidade: **MEDIUM** (lacuna de diagnóstico)
- Arquivo e linha: `events.cpp:1048–1062` e `:1069–1081`: log com `sptask_trace_due` (8 primeiras, depois 1/64); nenhum contador de `mq==0` nem de postagens por classe.

**SPDP-03 — Watchdog do ucode pode prender a thread de task por tempo desconhecido**
- Severidade: **MEDIUM** (a medir)
- Arquivo e linha: `librecomp/src/rsp.cpp:512–537` (100M transições); `events.cpp:1107–1134` (thread de task em série); `ultramodern/src/rsp.cpp:19–46` (medição amostrada 8 + 1/64).
- Esperado: duração de `run_task` por tipo, contagem de disparos do watchdog.
- Observado: não medido. Amostragem atual não permite.

**SPDP-04 — `send_dl` bloqueado impede o DP (hipótese, já parcialmente instrumentada)**
- Severidade: **MEDIUM** (a medir). `events.cpp:1233–1281` (`g_current_dl_*` existe; falta histograma).

**SPDP-05 — Pump e ticks: o log `monitor pump` é amostrado**
- Severidade: **LOW** (diagnóstico). `scheduler_tick.cpp:198–208` e `mesgqueue.cpp:386–397` (`vi_trace_due`): o contador de sucessos do pump não existe fora da amostragem.

#### 5.1 Discriminador para a Frente 2 (o que o DEV deve medir)

Hipóteses para "t1/t20 parados em `osRecvMesg`, 3–10 DL/s":

| Hipótese | Sinal esperado | Sinal se for falsa |
|---|---|---|
| **H1 — vazão do pump** (L1-03) | `pending` cresce linearmente enquanto todos parkados; ticks do pump com `pending>0` ≈ 20/s; idade de SP/DP entregue ≈ backlog/20 s | `pending` ≈ 0 durante a parada |
| **H2 — roteamento/registro** (T-14, SPDP-01) | `pending` ≈ 0 e `sp_complete`/`dp_complete` com `mq==0`, ou `mq` diferente do que o receptor espera | `pending` cresce e `sp_complete` tem `mq` válido |
| **H3 — task thread presa** (SPDP-03) | `run_task` com duração longa; watchdog disparado; sem `sp_complete` durante a parada | `run_task` curto e frequente |
| **H4 — gfx preso em `send_dl`** (SPDP-04) | `send_dl` sem saída; `g_current_dl_exit_seq` parado; sem `dp_complete` | `send_dl` com saída regular |

Só H1 é compatível com "fila viva e entrega lenta". As outras três deixam `pending` sem crescer.

#### 5.2 Gaps que a instrumentação do DEV precisa cobrir

Os gaps abaixo são os mínimos para fechar o diagnóstico. Hoje a maior parte dos logs está amostrada (8 primeiras + 1/64) ou ausente no console.

| # | Gap | Onde instrumentar | Por que |
|---|---|---|---|
| G1 | Registro de `osSetEventMesg` (evento, `mq`, `msg`, contagem), sem amostragem para SP/DP/AI/SI | `events.cpp:185–205` | Prova que `sp.mq` existe antes da primeira conclusão (H2) |
| G2 | Primeiro `mq` usado em `sp_complete`/`dp_complete` e contador de `mq==0` | `events.cpp:1044–1081` | H2, SPDP-01 |
| G3 | Contadores **não amostrados** por classe (VI, AI, SP, DP, SI): postados, entregues, recolocados, descartados | `events.cpp:940, 968, 1059, 1078, 1509`; `mesgqueue.cpp:377–480` | Taxa de chegada vs drenagem (H1) |
| G4 | `pending` (gauge) e taxa de drenagem por segundo, na linha `[perf]` a cada 5 s | `scheduler_tick.cpp:211–240` (linha `[perf]`) | Confirma ou refuta H1 sem depender de log amostrado |
| G5 | Tempo com **todos os guests parkados** (início, fim) e a thread que tem o baton quando não está parkada | `threads.cpp:575–587`; `threads.cpp:216–251` (resultado do pump: entregou, pulou, vazio) | Mede a janela de vazão (L1-03) e substitui o watchdog removido (L1-04) |
| G6 | Idade da mensagem na entrega (timestamp de postagem em `QueuedMessage`) e máximo por classe | `mesgqueue.cpp:288–296, 316–322, 377–401` | Mede o atraso FIFO de SP/DP diretamente |
| G7 | Latência de task: `t_submit` (`events.cpp:1468`), `t_dequeue` (`:1120`, `:1202`), `t_sp` (`:1044`), `t_dp` (`:1065`), `t_wake` (`mesgqueue.cpp:690–704`) | `events.cpp` e `mesgqueue.cpp` | Localiza onde o tempo se perde |
| G8 | Duração de `run_task` por tipo e disparos do watchdog (contadores, não amostra) | `librecomp/src/rsp.cpp:378–544`, `ultramodern/src/rsp.cpp:19–46` | H3, SPDP-03 |
| G9 | Duração de `send_dl` (histograma) e tamanho de `action_queue`/`sp_task_queue` (`size_approx`) | `events.cpp:1233–1281`; `:1160–1162` | H4 |
| G10 | Census periódico quando todos parkados > N s: threads, `blocked_on_recv`, `mq` que cada thread espera, comparação com `ultramodern_get_event_queues` (`events.cpp:212–218`) | `threads.cpp` (novo, não abortivo) | Nomeia a fila que a t1 espera e a compara com o `sp.mq` registrado |
| G11 | Contador de `do_send BAD mq_` (`mesgqueue.cpp:606–621`; `fprintf` não chega ao console) | `mesgqueue.cpp:606–621` | SPDP-01 |
| G12 | `data_ptr`/`data_size` do aspMain fora de faixa (`rsp_aspmain_hook.cpp:163–170`) | `rsp_aspmain_hook.cpp` | T-18 |

Ordem sugerida: G3 + G4 + G5 primeiro (uma execução), depois G6/G7 para confirmar o atraso FIFO, depois G8/G9/G10 se H1 for refutada.

### 6. Riscos identificados

- **Gargalo de vazão (L1-03):** com todos os guests parkados, a entrega fica limitada a ~20 msgs/s. Cada passo de jogo que espera 2–3 mensagens cai para ~7–10 passos/s, compatível com os 3–10 DL/s. Risco de diagnóstico errado: o DEV pode procurar falha de SP/DP quando o problema é de vazão.
- **Diagnóstico cego (L1-04, SPDP-02, G3–G5):** após `d24f4bf` e com logs amostrados, uma parada de 44 s não deixa rastro. Risco de repetir a investigação sem conclusão.
- **Código velho executado (L1-02):** após DMA parcial ou escrita de CPU na janela, o JIT pode executar código obsoleto sem sinal. Difícil de diagnosticar.
- **Travamento ou morte no console por JIT (L1-01, L1-05):** sem SEH e com codegen concorrente abandonado. O JIT está **ligado por padrão** (`PSR_DYN_JIT`, e agora é operável pelo arquivo do console, `main_ps4.cpp:603–662`).
- **Diagnóstico ausente em crash (L1-06, L1-07):** estouro de pilha ou travamento do dump deixam o console sem informação; o Conker documenta o caso de CE-34878-0.
- **Perda de mensagem confiável (SPDP-01):** `mq` nulo gera fila eterna que ocupa o pump.
- **Performance de shader (L1-12):** compiladores competindo com os cores do jogo.
- **Persistência do cache (L1-11):** se o `pipelines.bin` não for escrito corretamente, cada boot recompila pipelines (custo de segundos por pipeline no RADV, segundo o próprio commit).

### 7. Recomendações

**Ao DEV (ordem de prioridade):**
1. Antes de nova execução para diagnóstico: instrumentar G3, G4 e G5 (contadores não amostrados, `pending` na linha `[perf]`, janela de parada). Não alterar a lógica de entrega até o discriminador de §5.1 rodar.
2. Corrigir a vazão de `d24f4bf` (L1-03). Opções, da menor para a maior mudança: (a) no ramo "todos parkados", drenar em laço enquanto houver mensagem e houver thread a acordar, em vez de uma; (b) reduzir a espera do pump quando `pending>0` (não dormir 50 ms); (c) acordar o pump por sinal ao postar (`post_rcp_event`) em vez de polling. Remover a frase "VI coalescing absorbs the latency" do commit e da documentação.
3. Restaurar um sinal de parada (L1-04): census não abortivo e log quando todos parkados por mais de N s.
4. SEH no ORBIS (L1-01): envolver `jit_compile_inner` do worker em `try/catch(...)` e corrigir o comentário em `overlays.cpp:3957–3963`. Até lá, desligar o JIT no console (`PSR_DYN_JIT=0` por padrão em `psr_flags`), o que já é possível sem recompilar.
5. Invalidação (L1-02): guardar o tamanho de cada vram rastreada e comparar por faixa de sobreposição; logar o estouro do ring de 256; cobrir escritas de CPU (ou revalidar por hash, como o caminho de fragmento já faz); usar `func_map_erase_addr` em `recomp_dynjit_invalidate`.
6. Serializar o codegen (L1-05) ou desligar o JIT após o primeiro estouro de orçamento (fail-closed).
7. Crash handler (L1-06, L1-07): `sigaltstack` por thread em `ps4_thread_wrap.cpp` e `SA_ONSTACK` em `install_crash_handlers`; timer de segurança de 15 s antes do dump, como o Conker.
8. Clock (L1-09): adicionar `freq < 1000000` → fallback.
9. Cache de pipeline (L1-11): usar POSIX na escrita e `ps4_data_dir()`; verificar o tamanho do arquivo no console.
10. SPDP-01: contar `mq==0`; após N recolocações, descartar com log.
11. Prioridades RT64 (L1-12): avaliar o mapeamento do Conker após o diagnóstico de SP/DP.

**Ao CTO:**
1. **Não aprovar `d24f4bf` e não usar como base de comparação de desempenho** até L1-03 ser corrigido ou medido. A premissa do commit está errada.
2. **Decidir o estado do JIT no console:** `2bf17b4` deixou a SEH e a invalidação incompletas e o JIT está ligado por padrão. Recomendo desligar por padrão no console (é agora uma mudança de arquivo, sem recompilar) até L1-01 e L1-02 fecharem. Confirmar se houve aceite escrito de risco; não encontrei no repositório o registro do aceite. A análise aqui considerou as ressalvas do `dynjit-audit-QA-REPORT.md`.
3. Com a referência Conker: o modelo de entrega do runtime (pump com todos parkados) **não existe no Conker** (o scheduler não foi alterado). É um modelo nosso, sem validação de referência. Priorizar medição antes de nova decisão de arquitetura.
4. Exigir auditoria separada de `6e57ce6` (ainda inclui `audio.cpp` não auditado, DYN-07).
5. Padronizar `git` de submódulos: `rt64` tem modo de arquivo (100755→100644) em dois arquivos; registrar ou reverter.
6. Corrigir a mensagem de `2bf17b4` (`do_rom_read` → `do_dma`).

**Próxima auditoria (quando houver evidência):** reauditar apenas o diff que corrige L1-03 e a instrumentação; depois executar o discriminador de §5.1 com os logs do DEV.

### 8. Status final

**FAIL**

Motivo, pelos itens bloqueantes:
- **L1-03 (HIGH):** `d24f4bf` reduz a vazão de entrega com todos os guests parkados para ~20 msgs/s, sem a coalescência que o commit afirma. Candidato principal ao gargalo SP/DP. Bloqueia a conclusão do diagnóstico.
- **L1-01 (HIGH):** a SEH prometida no `dynjit-audit-QA-REPORT.md` não existe no ORBIS, e o comentário do código afirma o contrário.
- **L1-02 (HIGH):** DYN-02 só cobre o início da função e só o DMA ROM→RDRAM.

Por commit: `2bf17b4` FAIL parcial; `6e57ce6` não reauditado (aberto); `d24f4bf` FAIL; `e2e8077` PASS WITH WARNINGS; `1f5614e` PASS WITH WARNINGS; `53c67b7` PASS WITH WARNINGS (não executado); `3a66374` clock PASS, crash handler PASS WITH WARNINGS; `51f213c` PASS WITH WARNINGS; `90f539d` PASS WITH WARNINGS.

Nenhum teste dinâmico foi executado (build ORBIS, console e regressão desktop NÃO EXECUTADOS). Nenhum PASS foi declarado para teste obrigatório pendente.
