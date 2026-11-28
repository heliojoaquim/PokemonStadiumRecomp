# PS4 — Fase 6.A: Cross-build do RT64 (Gates A1/A2) — Relatório

**Data:** 2026-11-28 · **Autor:** Agent CTO (implementação: agente dev; revisão: CTO)
**Branch RT64:** `ps4/orbis-window` (commit `c323732`, base `821a867`) · **Sem push, sem alteração de pins**

---

## 1. Escopo executado

| Item | Resultado |
|---|---|
| Bundle `orbis-sdk-v1` re-download + verificação | ✅ SHA-256 `f4f079a4…` confirmado; extraído em `~/stadiumPS4/orbis-sdk-v1` (persistente) |
| Toolchain dedicado | `ps4_test/ps4-rt64-toolchain.cmake` (derivado, original intacto): `-D__ORBIS__ -D__PS4__ -DPS4 -DORBIS`, `-march=btver2 -mno-avx`, `-D_GNU_SOURCE`, link.x do bundle, `--no-rosegment` |
| Branch `__ORBIS__` no RT64 | 13 arquivos, +261/−22 — **aditiva**; Windows/Linux/Android/Apple intocados; `RT64_SDL_WINDOW_VULKAN` intocado |
| **Gate A1** | ✅ **PASS** |
| **Gate A2** | ✅ Binário construído (execução em console pendente) |

## 2. Gate A1 — evidência (verificada pelo CTO)

```
/tmp/rt64-ps4-build/rt64.a — 14.315.968 bytes
SHA-256 3bc5e8ed35dad1783e67f7f556d6170317f3470c85d96750cfc0d604b95923bc
(rebuild do zero reproduz o mesmo hash — build determinístico)

Símbolos definidos (llvm-nm-18, verificação direta):
  RT64::CreateVulkanInterface / RT64::SetVulkanLoaderHook
  volkInitializeCustom / vmaCreateAllocator
Símbolos indefinidos SDL/NFD/X11: 0
ELF64 REL, OS/ABI FreeBSD (alvo Orbis correto)
```

Principais resoluções de build: `file_to_c` executado com compilador **host** (ELF PS4 não roda mid-build); re-spirv `EXCLUDE_FROM_ALL` (a CLI depende de `__cxa_thread_atexit_impl`, ausente na musl do OpenOrbis); zstd sem dictBuilder (`qsort_r` glibc); `<cmath>` explícito em `rt64_math.h` (libc++/musl).

## 3. Descoberta de projeto — vkloader × volk (contrato de link)

`libps4-vkloader.a` (shim do bundle) e o `volk` embutido no RT64 **não podem coexistir** no mesmo link: ambos definem os entry points Vulkan globais. Solução adotada (arquiteturalmente superior): **o RT64 usa `volkInitializeCustom` com um hook instalado pelo título** — nova API `RT64::SetVulkanLoaderHook(PFN_vkGetInstanceProcAddr)` — apontando para `vk_icdGetInstanceProcAddr` do RADV estático direto. O vkloader fica desnecessário para o jogo final.

**Contrato novo para o título PS4:** chamar `RT64::SetVulkanLoaderHook(&vk_icdGetInstanceProcAddr)` **antes** de `RT64::CreateVulkanInterface()`.

## 4. Gate A2 — probe (sem VkDevice; executar no console é a etapa seguinte)

O probe valida, no caminho **não modificado** do RT64: hook → `volkInitializeCustom` → `vkCreateInstance` (API 1.2 + `VK_KHR_surface` + `VK_EXT_headless_surface`) → `vkCreateHeadlessSurfaceEXT` → `vkEnumeratePhysicalDevices` (nome/API/driver) → caps do surface → impressão de `shaderFormat` (esperado: SPIRV). Sem retorno de `main` (lição 5.3E).

| Artefato | SHA-256 |
|---|---|
| `output/RT64GateA2_BREW00083.pkg` (com `sce_module/`) | `65f4fb889ce5d5303772a3c6833c6a3ac5e6b23120c9819a7d21dfff5b5ab8df` |
| `eboot.bin` (idêntico ao embutido no PKG) | `f3750a88faeea5f54b2103eead6323935ba9a9bdc6e4fcd108829ff669bd3141` |
| `rt64.a` | `3bc5e8ed35dad1783e67f7f556d6170317f3470c85d96750cfc0d604b95923bc` |

Cópia de segurança dos artefatos: `~/stadiumPS4/rt64-ps4-artifacts/`.

## 5. Riscos/observações registrados

1. **`thread_local` destrutores vazam** (stub `orbis_thread_atexit_impl` do bundle) — decisão de design para a fase do jogo (A3+): implementação real ou evitar `thread_local` com destrutor.
2. **Inspector ImGui** sob `__ORBIS__`: backend Vulkan mantido, mas sem `io.DisplaySize` pode assertar se `developerMode` ligar — desabilitar criação do Inspector na próxima passada (não bloqueia A2/A3).
3. **`texturePoolSize`**: monitorar `dedicatedVideoMemory` reportado pelo RADV no klog do A2/A3; capar se inflado (risco OOM GTA4).
4. `nativefiledialog-extended` no configure do desktop falha por `pkg-config` ausente no container — limitação pré-existente, não regressão (builds desktop fora do escopo desta fase).

## 6. Commits

| Repo/branch | Commit | Conteúdo |
|---|---|---|
| `lib/rt64` @ `ps4/orbis-window` | `c323732` | Branch `__ORBIS__` completa (13 arquivos) |
| repo principal @ `ps4/phase-5.3` | (este commit) | `ps4-rt64-toolchain.cmake`, `rt64_gate_a2/`, este relatório |

## 7. Gate A2 em console — **PASS (2026-11-28)**

Execução física no console (FW 13.50 + GoldHEN 2.4b18.14, klog porta 3232):

```
GATE_A2 hook installed (vk_icdGetInstanceProcAddr)
GATE_A2 volk ok
GATE_A2 vkCreateInstance ok (RT64 VulkanInterface valid)
GATE_A2 RT64 capabilities: shaderFormat=SPIRV
GATE_A2 vkCreateHeadlessSurfaceEXT ok (VkSurfaceKHR=0x200400440)
GATE_A2 vkEnumeratePhysicalDevices: 1 device(s)
GATE_A2 GPU: 'PlayStation 4 Liverpool (RADV ORBIS) (RADV LIVERPOOL)' api=1.3.359 driver=0x06802063 type=1
GATE_A2 surface caps: 4294967295x4294967295 (min 4 max 0 images), usage=0x8009F
GATE_A2 surface formats: 2 · present modes: 1 · present-capable queue family: 0 of 1
GATE_A2 PASS: RT64 instance + headless surface + physical device + present path
```

Conclusões:
1. **A lib do renderer real do jogo bootstrapa no console** — caminho não modificado do RT64.
2. **Extent indefinido (`UINT32_MAX`) no caps do surface** — a criação do swapchain nas Fases B/C deve definir extent explícito (a branch `getWindowSize` já faz fallback 1920×1080; replicar no resize()).
3. Apenas FIFO como present mode — o caminho vsync-off do RT64 usará FIFO + `preciseSleepUntil` (fallback já suportado pelo código).
4. Lifecycle limpo (idling controlado, sem SIGSYS).

**Próximo gate — Fase B (autorização pendente):** estender o probe para `vkCreateDevice` com as 3 extensions requeridas do RT64 (swapchain, scalar_block_layout, descriptor_indexing) + features chain, e imprimir `RenderInterfaceCapabilities` completa **incluindo `dedicatedVideoMemory`** — fecha o risco de heap inflado/OOM.

## 8. Fase 6.B (Gates B1/B2) em console — **PASS (2026-11-28)**

Probe `rt64_gate_b` (pkg `de68b71b…`, eboot `712e3823…`), captura completa em
`docs/evidence/PS4_RT64_GATE_B_klog_20261128.txt` (SHA `b545e1a4…`):

```
GATE_B1_EXT required 3/3 (swapchain, scalar_block_layout, descriptor_indexing)
GATE_B1_FEATURES_PHYS descriptorBindingPartiallyBound=1
                      descriptorBindingVariableDescriptorCount=1
                      runtimeDescriptorArray=1 scalarBlockLayout=1
GATE_B1_DEVICE ok (VkDevice=0x20041d4c0) — via RenderInterface::createDevice do RT64
GATE_B1_DEVICE dedicatedVideoMemory=1386905600 (1322.7 MiB)
GATE_B2_MEM heaps=2: 661.3 MiB (system) + 1322.7 MiB DEVICE_LOCAL; match=yes
GATE_B2_DMEM sceKernelGetDirectMemorySize = 4608.0 MiB → uso projetado 28.7%
GATE_B2_POOL RT64 texturePoolSize = 881.8 MiB
GATE_B2_PIPE_COMPUTE ok · GATE_B2_PIPE_GRAPHICS ok
GATE_B2_PASS
```

Conclusões: bindless do RT64 100% disponível no console; heaps do RADV
realistas (o cenário GTA4 de heap inflado → OOM **não** se materializa);
ray tracing ausente (esperado no Liverpool — degradação graciosa já suportada);
MSAA 1/2/4/8× disponível (mask 0xF); pipelines compute+graphics criados pela
RHI do RT64 com SPIR-V de DXC vendorizado.

**Fases A e B encerradas. Fase C (primeiro pixel do RT64 na TV) liberada para
autorização.**

Incidente de processo registrado: o primeiro "pkg do Gate B" enviado continha
o eboot da Fase A por erro de caminho no `_build_pkg.ps1` (corrigido no commit
`7526b2b`) — o banner do app imprimia "Gate A2" após a "instalação do Gate B".
Correção de processo adotada: conferir o hash do eboot DENTRO do pkg antes de
todo envio.

## 9. Fase 6.C em console — **PASS (2026-11-28)** — primeiro frame do RT64 na TV

Jornada: swapchain do RT64 criada e 300/300 frames apresentados (klog limpo,
60.77 fps) mas TV preta. Diagnóstico em 2 rounds (readback + bissecção de
VkSwapchainCreateInfoKHR com cores na TV) isolou a causa raiz:

- **Causa:** RT64 pede B8G8R8A8_UNORM (44); o WSI Orbis oferece
  [37=R8G8B8A8_UNORM, 43=R8G8B8A8_SRGB]. A busca sem fallback saía pelo
  early-return com pickedSurfaceFormat={format=VK_FORMAT_UNDEFINED}; a
  swapchain era criada com formato 0 — RADV aceita, flips 'bem-sucedidos',
  TV preta.
- **Prova:** bissecção na TV — verde (params triângulo, fmt 37) pinta;
  amarelo (+TRANSFER_SRC) pinta; magenta (params RT64 + fmt 37) pinta;
  vermelho (params RT64, fmt 0) preto.
- **Fix (commit c439a99):** fallback __ORBIS__ para R8G8B8A8_UNORM com
  atualização do format (framebuffers consistentes) + falha ruidosa se
  nenhum formato casar. librt64.a: b7c2884b → 6ebed978.
- **Validação final (usuário, TV):** BRANCO no caminho RT64 integral + verde/
  amarelo/vermelho pintando. **O ciclo de apresentação completo do RT64
  funciona no console.**

**Próximo bloqueio conhecido (Fase D):** src/render/rt64_shader_library.cpp:602
fixa RenderFormat::B8G8R8A8_UNORM nos pipelines do Video Interface (TODO no
código) — com a swapchain em R8G8B8A8_UNORM, o render pass do VI precisa usar
o formato da swapchain. Item nº 1 da Fase D.

## 11. Fase 6.E em console — **PASS (2026-11-28)** — framebuffer N64 via VIRenderer

- Probe rt64_gate_e: RT64::Application real (raster shader + zstd + re-spirv +
  ubershaders + threads) sobre Core sintético (8 MiB RDRAM, VI 320x240 RGBA5551).
- **Causa raiz do round 1 (tela preta, presents=1):** o probe escrevia
  VI_H_START como valor de pixel cru; o registrador e EMPACOTADO
  (hEnd:10|pad:6|hStart:10|pad:6) — hStart=0 => visible()==0 (rt64_vi.cpp:60) =>
  State::updateScreen deixa de enfileirar presents. Fix: VI_H_START=(108<<16)|428
  (verificado compilando o decode real no host: visible=1).
- **Validação (usuário, TV):** 4 faixas verticais RGBY com gradiente + barra
  branca deslizando, escalado 320x240->1080p Nearest, ~1.7 s de animação e idle
  projetado. **O caminho completo N64 -> updateScreen -> WorkloadQueue ->
  PresentQueue -> VIRenderer -> swapchain -> HDMI funciona no console.**
- Dupla captura estreada: probes gravam klog + /data/gate_log.txt (truncado por
  run), puxável via _fetch_console_log.ps1 — imune às quedas de Wi-Fi.
- librt64.a inalterado (b187bf4b). Eboot do run: 24a63680 (pkg d2773c42,
  enviado via FileZilla pelo usuário após o FTP caprichar).
- **Pendência nova (usuário):** fechar o app pelo botão PS termina com erro
  (padrão CE-34878-0). Suspeita: o kernel 13.50 exige submitDone do GPU no
  suspend (visto: CPU_FAULT_SUBMITDONE_TIMEOUT_IN_SUSPEND_ASYNC no Gate B) —
  investigar o fechamento grácil (evento de suspend + quiesce GPU / saída
  limpa) como tarefa própria.

## 12. Fechamento gracil — **RESOLVIDO (2026-11-28)**

- **Causa do CE-34878-0 no fechamento:** o kernel (FW 13.50) exige o handshake
  sceGnmSubmitDone() de todo app GNM no suspend/close (evidencia:
  CPU_FAULT_SUBMITDONE_TIMEOUT_IN_SUSPEND_ASYNC). Apps sem GPU fecham limpos;
  apps GPU/RADV sem o sinal tomam fatal no suspend.
- **Fix (commit 24e741b):** padrao documentado do Stremio-PS4 —
  sceSystemServiceGetStatus() a 10 Hz; quando system UI overlaid/in background,
  sceGnmSubmitDone(). Prototipos reais: GnmDriver.h:252 + SystemService.h:70
  (stubs do bundle confirmados via llvm-nm). Novo NEEDED: libSceSystemService.
- **Validacao (console, usuario):** app fechou via botao PS SEM erro. klog
  (cabo, listener-servico): GATE_F_ARMED / SUBMITDONE initial rc=0 /
  GATE_F_AWAY overlaid=1 / away calls #1-#10 rc=0.
- **Rede:** console agora CABO direto ao PC (192.168.137.10, faixa ICS do
  Windows) — FTP 3s (era 34-90s no Wi-Fi), klog sem quedas.
- **Fases A-E + fechamento gracil: ENCERRADAS. Restante: Fase F (display list
  real do jogo + integracao do runner).**
