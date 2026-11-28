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

## 7. Próximo passo

**Gate A2 em console** (mesmo fluxo da 5.3E: instalar `RT64GateA2_BREW00083.pkg`, klog 3232, offline). Critério de sucesso no klog: `GATE_A2 volk ok`, `shaderFormat: SPIRV`, GPU Liverpool reportada, `GATE_A2 PASS`.
