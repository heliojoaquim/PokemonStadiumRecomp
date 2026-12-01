# PS4 FPS Investigation Log — Pokémon Stadium Recomp

> Registro central de todas as investigações/correções do FPS baixo (3-11 FPS no gameplay,
> meta 30 FPS estáveis). Atualizado em 2026-11-30 20:30. **Agentes novos: leia da seção
> "Estado atual" para baixo antes de propor qualquer mudança.**

## Estado atual (resumo executivo)

| Item | Status |
|---|---|
| Boot → gameplay | ✅ Funcionando (PKG com ROM, eboot bf5aa64a) |
| Estabilidade | ✅ 11+ min sem crash na sessão atual |
| **FPS gameplay** | ❌ **~7-9 FPS** (varia 3-11,5 conforme a cena) |
| Causa isolada | ✅ **`record_loop_checkpoint()` em TODO back-edge: ~100-200ns × centenas de milhares de iterações/frame = 50-100ms de bookkeeping** |
| Fix aplicado | ✅ Gate 1/64 no checkpoint (diagnóstico intacto a 1Hz; yield path intocado) — build/medição em andamento |
| Descartado | Present/swap chain, delivery do scheduler (pump 50ms), clock, GPU, áudio, VI |

## Cadeia de entrega medida (todas as taxas reais, janela de 665s, trace cumulativo)

```
VI ticks ............ 60/s  ✓ (vis_delta=302 por 5s)
Scheduler wakes ..... 148/s ✓ (wakes 45759→144448)
Áudio SP tasks ...... ~63/s ✓ (rate-limit ÷64 no trace)
Áudio out ........... 110/s ✓ (88% do real-time; rc=256 @ 32kHz)
Clock guest ......... ratio=1.000 ✓ (TSC fix funcionando)
osGetTime ........... ot_ratio=1.002 ✓
RT64 workloads ...... 7,04/s (78 linhas × 60 frames)
GPU (rt64frame) ..... 4-10ms/frame ✓
GFX tasks do JOGO ... ~7,1/s ✗ ← O JOGO SÓ PRODUZ 7 FRAMES/S
present ............. 7/s (consistente com gfx)
```

**Conclusão:** o gargalo é a execução do código guest recompilado na thread do jogo
(t6): cada frame custa ~143ms de host onde precisaria de ≤33ms (30 FPS). Todo o resto
do pipeline entrega 60/s e consome o que o jogo produz.

## Linha do tempo das hipóteses testadas

### 1. Present/swap chain (hipótese inicial — PARCIALMENTE CORRIGIDA, não é o gargalo)
- **Sintoma original:** 3-8 FPS com gpu=7ms; TV fluida a 60Hz.
- **H1: headless surface sem VSYNC** → patch VideoOut direto (sceVideoOutSubmitFlip +
  ORBIS_VIDEO_OUT_FLIP_30HZ). **REJEITADO no compile**: RADV custom já é dona do
  scan-out VideoOut (Fase 5.3C provada; segundo handle conflitaria e não teria buffers
  registrados). Patch revertido; surface headless restaurada.
- **H2 (CORRETA, aplicada):** RADV anuncia VK_KHR_present_id/present_wait mas a WSI
  VideoOut custom **nunca sinaliza os present IDs** → `vkWaitForPresentKHR` estourava
  timeout de 100ms TODO frame no PresentQueue (`rt64_present_queue.cpp:447`).
  **Fix:** `capabilities.presentWait = false` no ORBIS (`rt64_vulkan.cpp`, com comentário
  causal). Padrão existente: workaround NVIDIA multi-monitor no `detectPresentWait()`.
  Resultado: stall do present saiu do caminho; FPS 3-8 → 7-9 (marginal, o gargalo era outro).

### 2. Delivery do scheduler — "pump 1/50ms" (HIPÓTESE PRINCIPAL POR 2 SESSÕES — DESCARTADA)
- Origem: auditoria QA (lote 6.N / dynjit) marcou como "principal divergência vs Conker"
  o modelo "threads parkadas + pump a cada 50ms" (`threads.cpp:216-251`,
  `scheduler_tick.cpp:147`). Conker-PS4 NÃO mexe no scheduler.
- **Medição que descartou (trace 665s):**
  - `pending` do external queue quase sempre 0-1 (nunca acumula 3 VIs como o pump causaria)
  - `monitor pump` agiu só 25x em 665s
  - requeue=0, coalescible-drops=0
  - switches (229/s) NÃO correlacionam com FPS (janela 3,0 FPS=2210 trocas; 11,5 FPS=1304)
- Segunda IA independente chegou ao mesmo veredito com os mesmos dados e retirou a
  sugestão de condition_variable no pump.
- O pump fica como mecanismo de safety-net (não remover).

### 3. Clock / timing (CORRIGIDO EM LOTES ANTERIORES — confirmado não-ser-gargalo)
- `[perf] clock ratio=1.000 (guest_ms=5033.0 wall_ms=5033)` e `ostime ot_ratio=1.002`.
- Fix TSC (`ps4_clock_wrap.cpp`) funcionando. Não é o gargalo.

### 4. GPU / RT64 (SAUDÁVEL)
- `[rt64frame] rsp=0.02ms fbsetup=0.5-0.8ms record=0.2-0.8ms submit=0.2ms gpu=4-10ms`.
- Pipeline cache salvando (442KB). RT64 processa tudo que o jogo submete.

### 5. Código guest recompilado (GARGALO ATUAL — em investigação)
- Thread t6 (jogo): loops com back-edge em `0x8005B040` (funcs_42.c) iterando a cada
  23-112ms; t5 também ativa (0x80001668/0x80001988, 4-104ms).
- t1=idle parkada (normal), t7/t20 parkadas há 67-71s (subsistemas raros).
- Custo teórico verificado até agora:
  - `MEM_W/MEM_B/...` (recomp.h): macros INLINED (~4 instr/acesso) — barato ✓
  - Instrumentação por-call (todo JAL): prologue/epilogue + tailcall check ≈ 8-10 ops
    host/call ≈ ~1ms/frame — não explica 143ms sozinho
  - **PENDENTE de verificação:** `TRACE_ENTRY()` no prólogo (o que faz? está ativo?),
    densidade real de chamadas/frame, e se o desktop do MESMO código roda rápido
    (se sim: overhead é específico de Jaguar/instrumentação).
- Histórico relevante: o jogo já rodava 3-8 FPS ANTES da instrumentação dynjit/CF
  (tamanhos de eboot idênticos entre builds 16:04 e 19:17 sugerem código gerado igual).

### 6. Pendências menores (não-bloqueantes)
- Crash antigo (prev_crash): fragmento id=0x0 sem `[synth-frag] registered` → lookup
  miss em 0x8028A898 (tabela de saltos j) → chamada a 0x00000000 → SEGV 0x203fffffe0.
  Segunda IA sugere: declarar tabela+destinos como funções nos símbolos do fragmento;
  fazer lookup nulo abortar na hora. Sessão atual estável, mas revisitar.
- Save: `sceSaveDataMount2 -2137063416 (saves disabled)` — desabilitado de propósito
  neste lote; escrita em `saves/` falha. Bug separado.
- Flood de log: [pool]/[aload]/[pers] por segundo engolem o klog buffer (1s de backlog).
  Rate-limitar em vez de desligar (são nossa instrumentação).
- `scePadClose failed` repetido — higiene de cleanup do controle.

## Artefatos e onde estão

| Artefato | Caminho |
|---|---|
| Log central FPS (este arquivo) | `docs/PS4_FPS_INVESTIGATION_LOG.md` |
| Handoff p/ IA externa | `logs/ai_handoff/00_ANALISE_ATUAL.md` + traces |
| Traces console (gate, boot, klogs) | `logs/ai_handoff/`, `logs/klog/` |
| Fix presentWait | `lib/rt64/src/vulkan/rt64_vulkan.cpp` (~linha 3977) |
| Pump do monitor | `lib/N64ModernRuntime/ultramodern/src/threads.cpp:216` |
| Agendador do monitor (50ms) | `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp:68,165,213` |
| Entrega external msgs | `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (deliver_or_requeue, drain) |
| Emissor da instrumentação por-call | `n64recomp/src/cgenerator.cpp` (emit_call_prologue/epilogue, emit_tailcall_handling) |
| Loop hot da t6 | `generated/funcs_42.c:8726` (checkpoint 0x8005B040) |
| Build incremental | `/home/helio_coelho/stadiumPS4/ps4-game-build` (ninja) |
| PKG funcional | `output/IV0000-BREW00083_00-BREW000830000000.pkg` (201MB, com ROM) |
| Flags runtime | `/data/psr_flags.txt` (PSR_* env-style, `main_ps4.cpp:603`) |

## Receita operacional rápida (para qualquer agente)

```bash
# Build incremental (só o que mudou):
wsl.exe -d Ubuntu bash -lc "ninja -C /home/helio_coelho/stadiumPS4/ps4-game-build -j6"

# Empacotar jogo COM ROM (package.sh básico NÃO inclui a ROM!):
#   staging: eboot.bin + baserom.z64 + sce_module/{libc,libSceFios2}.prx + sce_sys/param.sfo
#   (param.sfo extraído do PKG funcional com pkg_extractentry índice 9)
#   create-gp4 --content-id=IV0000-BREW00083_00-BREW000830000000 --files '...' && pkg_build

# Enviar:
powershell -ExecutionPolicy Bypass -File _send_pkg_to_ps4.ps1 -PkgPath output/<pkg>.pkg -Ps4Ip 192.168.137.10

# Logs do console:
#   klog:   _listen_klog.ps1 -Ps4Ip 192.168.137.10 -RunSec 60
#   FTP:    curl ftp://192.168.137.10:2121/data/gate_log.txt
#           curl ftp://192.168.137.10:2121/data/psr_boot_trace.log (usar --range)
```

## Próximos passos acordados (ordem de custo)

1. **Verificar `TRACE_ENTRY`** — ✅ FEITO (01/12): `game.toml trace_mode=false` → o gerador
   NÃO emite TRACE_ENTRY/TRACE_RETURN nas funções (`PKMNSTADIUM_TRACE_HOOKS` default 0,
   macro vazio). Custo por-call do anel de trace descartado para o código gerado.
   O `pkmnstadium_trace_entry` só roda em funções com hook manual (traces de asset).
2. **Contar back-edges/frame** — ✅ INSTRUMENTADO (01/12): contadores no
   `scheduler_tick_impl` por janela de 5s no `[perf] ticks:` — `calls` (total de
   back-edges), `drain` (achou external pending → caminho caro), `yield`, e
   `per-thread: tN:+dcount` (iterações por thread via slot.count). **O número `calls`
   decide:** ~centenas de milhares/frame → custo por-back-edge domina; ~poucos milhares →
   a thread do jogo está BLOQUEADA em outra coisa.
3. **Teste A/B de codegen** — regenerar com instrumentação por-call OFF (dispatch_entry/
   tailcall do cgenerator) e comparar FPS no console. (custo: rebuild RecompiledFuncs ~1-2h)
4. Se (3) não resolver: perfil de hot loops da t6 (funcs_42.c) e comparação desktop×Jaguar.

## Rodada 01/12 — gate do checkpoint NÃO mudou o FPS

- Fix aplicado: `record_loop_checkpoint()` com gate 1/64 (era ~100-200ns por back-edge:
  2 loads guest + 3 stores atômicos + now_ms() + fetch_add).
- Resultado: **FPS idêntico (3,4-7,8)**. Conclusões:
  1. O custo do checkpoint não é o gargalo dominante, OU
  2. **Back-edges/frame são POUCOS** (milhares, não centenas de milhares) — se o jogo
     executasse 500k back-edges/frame, o gate (que custa 1 add+branch compartilhado)
     teria mudado algo. → A thread do jogo deve estar BLOQUEADA/esperando, não girando
     em loops instrumentados.
- Nova instrumentação (neste build): `[perf] ticks: calls=N drain=N yield=N | per-thread: tN:+dcount`
  na janela de 5s — mede a taxa real de back-edges e o mix de caminhos do hot path.

## Rodada 02/12 — medição do tick rate + -O3 rebuild (em andamento)

- `[perf] ticks:` revelou: `calls=520k-1.6M/5s` (104k-327k/s), `drain=14-25/s`, `yield=0`.
- `t6:+572/+24794/+7493/+225` por 5s window — huge variance = scene-dependent work.
- `t5` quase parkada (2-4 iters/5s). `t3` (scheduler) 4-11 iters/5s — só acorda ~1x/frame!
- Interpretação: a thread do jogo realmente executa 143ms de código guest por frame.
  O scheduler só acorda uma vez por frame porque o jogo submete 1 gfx task/frame.
- Hipótese: o código gerado (com per-JAL dispatch_entry/tailcall/SP checks) é ~4-8x
  mais lento que o vanilla no Jaguar. Testando com -O3 (rebuild em andamento).

- Fix aplicado: `record_loop_checkpoint()` com gate 1/64 (era ~100-200ns por back-edge:
  2 loads guest + 3 stores atômicos + now_ms() + fetch_add).
- Resultado: **FPS idêntico (3,4-7,8)**. Conclusões:
  1. O custo do checkpoint não é o gargalo dominante, OU
  2. **Back-edges/frame são POUCOS** (milhares, não centenas de milhares) — se o jogo
     executasse 500k back-edges/frame, o gate (que custa 1 add+branch compartilhado)
     teria mudado algo. → A thread do jogo deve estar BLOQUEADA/esperando, não girando
     em loops instrumentados.
- Nova instrumentação (neste build): `[perf] ticks: calls=N drain=N yield=N | per-thread: tN:+dcount`
  na janela de 5s — mede a taxa real de back-edges e o mix de caminhos do hot path.
