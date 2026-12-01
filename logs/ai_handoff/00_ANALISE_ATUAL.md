# Pokémon Stadium Recomp PS4 — Handoff de análise (2026-11-30 20:00)

## Objetivo
Port de Pokémon Stadium (N64Recomp + N64ModernRuntime + RT64 + RADV custom) para PS4
(GoldHEN, FW 13.5x). Jogo boota e roda, mas a **gameplay trava em ~9,3 FPS** apesar de
todo o pipeline de render saudável.

## Estado atual (medições desta sessão)

### O que está SAUDÁVEL (verificado por log)
| Métrica | Valor | Fonte | Avaliação |
|---|---|---|---|
| VI ticks | 302 em 5s = **60,4 Hz** | `[perf] vis=17966 (last 5s: 302)` | ✓ correto |
| Clock guest | `ratio=1.000 (guest_ms=5033.0 wall_ms=5033)` | `[perf] clock` | ✓ perfeito (fix TSC funcionando) |
| osGetTime | `ot_ratio=1.002` | `[perf] ostime` | ✓ preciso |
| GPU render | gpu=4–10ms/frame (avg 60) | `[rt64frame]` no gate_log | ✓ 60+ FPS capability |
| RSP/record/submit | 0.02/0.2–0.8/0.2 ms | `[rt64frame]` | ✓ |
| Pipeline cache | salvando a cada batch | `[pipeline cache] saved` | ✓ |
| ROM | `ROM ok` + assets carregando | gate_log + klog | ✓ PKG com baserom.z64 |

### O que está QUEBRADO
| Métrica | Valor | Interpretação |
|---|---|---|
| **present_fps** | **9,3** (47 presents em 5033ms) | o jogo avança só 9,3 frames/s |
| **switches** | **1234 em 5s = 247/s** | MUITO baixo p/ 7+ threads (saudável = milhares/s) |
| **t1 (game thread)** | `pc=0x80001B04 (296422ms)` | mesma PC há ~296s = **spin 100% CPU** em loop de espera |
| t7 | `0x800196A0 (11242ms)` | ~11s na mesma PC |
| t20 | `0x80000D38 (11271ms)` | ~11s na mesma PC |

### A conta que fecha
9,3 FPS ≈ 107 ms/frame ≈ **2 interações do pump de 50 ms por frame**.
VI entrega 60 eventos/s, mas o jogo converte só 9,3/s em frames.

## Hipótese principal (a ser validada)
O **modelo de entrega do scheduler PS4** ("threads estacionadas/parkadas" + 
`ultramodern_monitor_pump` rodando a cada ~50 ms) limita a cadência de despertar das
threads guest. O QA-6N/Dynjit já tinha sinalizado:

> "Entrega com todos parkados: pump 1/50 ms (threads.cpp:216–251, scheduler_tick.cpp:147)
>  Referência não tem esse pump. Conker também não mexe no scheduler.
>  **Principal divergência**: modelo de entrega não validado por nenhuma referência."

O Conker-PS4 (mesma pilha, 30 FPS estáveis no console) **NÃO altera o scheduler** —
usa o ultramodern original (threads bloqueiam em condvars reais e são acordadas
diretamente pelos produtores de evento).

## Já corrigido nesta sessão (não é mais o gargalo)
1. `capabilities.presentWait = false` no ORBIS (`rt64_vulkan.cpp`): o RADV custom
   anuncia VK_KHR_present_id/present_wait mas a WSI VideoOut nunca sinaliza os IDs →
   `vkWaitForPresentKHR` estourava timeout de 100 ms TODO frame no PresentQueue.
   Aplicado; o FPS subiu marginalmente (3-8 → 9,3) e o stall do present saiu do caminho.
2. PKG anterior sem `baserom.z64` → "FATAL: ROM not found at /app0/baserom.z64".
   PKG remontado com a ROM (201 MB) — jogo agora boota e roda.

## Arquivos nesta pasta
| Arquivo | O que é |
|---|---|
| `gate_log.txt` | canal cru do app (rt64): boot + `[rt64frame]` + pipeline cache (COMPLETO, 8 KB) |
| `psr_boot_trace.tail1MB.log` | ÚLTIMO 1 MB do trace do app: `[sched]`, `[vi]`, `[perf]`, `[aud]`, `[sptask]` — é aqui que está a evidência do gargalo |
| `gate_log_prev_crash.txt` | gate_log da execução anterior (crash) |
| `klog_20261130_192706.log` | klog console: boot do PKG SEM ROM (FATAL ROM not found) |
| `klog_20261130_194759.log` | klog console: boot do PKG COM ROM (jogo rodando, assets, save error benigno) |

## Pistas para procurar nos traces
- `[perf]` (psr_boot_trace.tail1MB.log): vis/switches/present_fps/clock/ostime a cada 5 s
- `[sched] pc:` — PC por thread guest com tempo acumulado (t1 em 0x80001B04 há 296 s)
- `[vi] post->ext ... coalescible=0|1 pending=N` — eventos VI sendo postados/coalescidos
- `[sched] progress: switches=N (last thread=k)`
- `ultramodern_monitor_pump` em `lib/N64ModernRuntime/ultramodern/src/threads.cpp:216+`
  (receita atual: pega o baton → `wait_for_external_message_timed(rdram, 0)` → acorda 1
  thread do running_queue → solta baton → signal)
- `scheduler_tick.cpp:147` — onde o pump é agendado (cadência ~50 ms)

## Perguntas abertas
1. O que exatamente o jogo espera em 0x80001B04 (t1)? É fila VI? mutex guest? idle loop?
2. Por que o pump de 50 ms foi introduzido (histórico: "todos parkados") — qual problema
   original ele resolvia (spin do guest travando núcleos?) e o que quebra ao removê-lo?
3. Seria suficiente trocar a entrega por wakeup direto (condvar/semáforo por fila) como
   no ultramodern original, mantendo apenas o baton de exclusão?
4. t7=0x800196A0 e t20=0x80000D38 parados há 11 s — threads guest parkadas para sempre?
   (t20 pode ser o idle thread; t7 = thread de áudio ou VI do jogo?)

## Ambiente
- PS4 original (launch), GoldHEN, FW 13.5x; IP 192.168.137.10
- Toolchain OpenOrbis v0.5.4 + bundle orbis-sdk-v1 (RADV/Mesa custom + WSI VideoOut)
- Build: `/home/helio_coelho/stadiumPS4/ps4-game-build` (ninja incremental OK)
- `/data/psr_flags.txt` disponível no console para flags de runtime
