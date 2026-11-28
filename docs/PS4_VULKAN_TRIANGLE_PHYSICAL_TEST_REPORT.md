# PS4 Vulkan Triangle — Relatório de Teste Físico (Fase 5.3E)

**Data da execução:** 2026-11-28
**Resultado:** ✅ **SUCESSO — 1024/1024 frames apresentados na GPU do PS4**
**Autor:** Agent CTO · Protocolo: `PS4_VULKAN_TRIANGLE_PHYSICAL_TEST_PROTOCOL.md`

---

## 1. Ambiente de Execução

| Item | Valor |
|---|---|
| Console | PS4 (modelo do usuário), Firmware **13.50** |
| Desbloqueio | **GoldHEN v2.4b18.14** via browser (suporte oficial a 13.02–13.52) |
| Klog | Servidor klog do GoldHEN, porta TCP 3232 |
| Rede | Offline no teste final (primeira tentativa teve PSN/update-check — ver §6) |

## 2. Artefato Instalado

| Item | Valor |
|---|---|
| PKG | `output/VulkanTriangleSmoke_repkg_sce_module.pkg` |
| SHA-256 | `725adf302cc27960df3d3712e39aa92aa198a9c9bcecd4b461f52880769b5221` |
| Conteúdo | `eboot.bin` **byte-idêntico** ao build 5.3C original (`1d7b4dfe…`) + `sce_module/libc.prx` + `sce_module/libSceFios2.prx` + param.sfo/icon0/keystone |
| Empacotamento | `ps4_test/package.sh` (receita OpenOrbis comprovada neste console) |
| Título no dashboard | "OpenOrbis Toolchain Test" (cosmético; TITLE_ID `BREW00083`) |

## 3. Resultado por Etapa do Protocolo

| Etapa | Resultado |
|---|---|
| Instalação (Package Installer) | ✅ OK |
| Spawn do `eboot.bin` | ✅ OK |
| `vkCreateInstance` | ✅ OK |
| `vkCreateHeadlessSurfaceEXT` | ✅ OK |
| Enumeração de GPU | ✅ 1 device |
| `vkCreateDevice` (queue family 0, graphics+present) | ✅ OK |
| Swapchain | ✅ 5 imagens, **1920×1080**, formato **37 = `VK_FORMAT_B8G8R8A8_UNORM`**, colorSpace 0 |
| Pipeline + shaders SPIR-V embutidos | ✅ OK |
| Loop de 1024 frames | ✅ **1024/1024** |
| Imagem na TV | ✅ Triângulo RGB sobre fundo azul-escuro |

## 4. Métricas Coletadas (klog, linhas 1484–1557)

```
GPU: 'PlayStation 4 Liverpool (RADV ORBIS) (RADV LIVERPOOL)'
Vulkan API: 1.3.359 · Driver: 0x06802063 · Type: 1

Target frames:       1024
Submitted frames:    1024
Presented frames:    1024
Acquire errors:      0
Submit errors:       0
Present errors:      0
Total elapsed time:  17.035 seconds
Average FPS:         60.11 frames/sec
Result: >>> SUCCESS: 1024 FRAMES PRESENTED <<<
```

Observações técnicas:
- **Vsync lock demonstrado**: FPS converge para ~60,1 (foto final estável, sem tearing).
- **Vulkan 1.3** exposto pelo driver (app pediu 1.1) — relevante para o RT64, que consome recursos de 1.2/1.3 (timeline semaphores, sync2).
- Formato `B8G8R8A8_UNORM` confirma a anotação do GTA4-PS4 (0x80000000 class) e **resolve a observação R1** (troca de canais): as cores na TV estão corretas (vermelho no topo, verde na base direita, azul na base esquerda).
- A premissa make-or-break da auditoria (**present headless → flips reais no VideoOut**) está **comprovada**: o mapeamento do `wsi_orbis.c` funciona.
- Swapchain entregou 5 imagens (mais que o triple buffering pedido) — sem impacto.

## 5. Evidências Anexas

| Evidência | Local |
|---|---|
| Klog completo (1594 linhas) | `docs/evidence/PS4_VULKAN_TRIANGLE_5.3E_klog_20261128.txt` (SHA-256 `89c07776…`) |
| Foto da TV (triângulo estável) | `docs/evidence/` (a ser depositada pelo usuário; tirada em 2026-11-28) |
| PKG instalado | `output/VulkanTriangleSmoke_repkg_sce_module.pkg` |

## 6. Desvios do Protocolo

1. **Primeira tentativa (02:34)** usou o PKG original 5.3C `75c105d6…` e **falhou em <5 s** com `0xa0020102 (PRX_SCE_MODULE_LOAD_ERROR)`: o empacotamento do bundle deixou o PKG **sem `sce_module/`** (o guard silencioso `if [[ -f ]]` do `make-pkg.sh` não encontrou os PRXs no bundle). Diagnóstico por extração do PKG + klog.
2. **Correção aplicada**: reempacotamento do mesmo `eboot.bin` com `libc.prx` + `libSceFios2.prx` via `ps4_test/package.sh` — a receita já validada neste console nas campanhas HelloWorld/VideoOut/GNM. Sem recompilação, sem alteração de binário.
3. Console online durante a primeira tentativa (update-check PSN registrado no klog); offline na segunda.

## 7. Conclusões e Impacto no Roadmap

**Comprovado em hardware (FW 13.50 + GoldHEN):** a cadeia completa
`Aplicação Vulkan → RADV estático → GPU Liverpool → WSI Orbis → VideoOut → HDMI`.

**Bloqueador central do projeto removido.** A rota gráfica escolhida (RADV) é
executável no console do projeto. Consequências diretas:

1. **Fase 5.4 (validação de subsistemas RADV)** ganha base empírica: SPIR-V nativo, direct memory, mapeamento de módulos (requirement: staging de `sce_module` — corrigir `scripts/build.sh` do triângulo para incluir os PRXs).
2. **Fase 5.3D (prontidão para integração RT64)** desbloqueada — Vulkan 1.3 disponível.
3. **Ação corretiva de build** registrada: `ps4_test/ps4_vulkan_triangle/scripts/build.sh` deve empacotar com os PRXs (estágio `sce_module`), como o `repkg_gnm.sh`/`package.sh` fazem.
4. Nota: módulos de sistema (`.sprx`) não foram necessários — `libc.prx`/`libSceFios2.prx` do OpenOrbis bastaram.

**Próximas fases propostas:** 5.3F (higiene/commits autorizados) e 5.3D (plano de
integração RT64→RADV→VideoOut), em paralelo.
