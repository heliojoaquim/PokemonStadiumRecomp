## QA REPORT — Re-auditoria F-01/F-02/F-04 (PC dump + pi no-ops)

### 1. Identificação
- Tarefa: Re-auditoria da correção F-01/F-02/F-04 (commit informado aa0285a, "ps4: PC sample on the uncapped channel with sample age; reuse the pi no-ops", base d0b1254)
- Componente: `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp`, `lib/N64ModernRuntime/librecomp/src/recomp.cpp`, `lib/N64ModernRuntime/librecomp/src/pi.cpp`, `ultramodern/include/ultramodern/ps4_trace.hpp`
- Escopo: revisão estática do código no working tree. Build/eboot/strings NÃO repetidos (já verificados pelo CTO).
- Data da auditoria: 2026-11-30

**Ressalva de rastreabilidade (BLOQUEANTE para a parte "diff"):** os commits `aa0285a` e `d0b1254` NÃO existem neste repositório (`git cat-file` falha para ambos; refs: `main` d2029c6, `ps4/phase-5.3` 8eb6855, reflog até 8eb6855). Portanto não foi possível rodar `git diff d0b1254 aa0285a`. A análise abaixo foi feita sobre o **estado atual do working tree**, inferindo o que mudou. Para "outras linhas não foram trocadas" a afirmação é verificada pelo estado atual, não pelo diff. Pedido ao DEV: confirmar o hash/branch do commit (ou fazer push do ref).

### 2. Resumo executivo
- **F-01 — APROVADO.** A linha de PC usa `psr_trace_now` (sem budget). As demais linhas do monitor que foram verificadas continuam com limitação de taxa (`pump_trace_due`: primeiras 8, depois 1 a cada 64); `[thr] next=` permanece no canal budgetado.
- **F-02 — REPROVADO (MEDIUM).** O formato e a idade estão corretos, mas a inclusão da idade piorou o truncamento do buffer de 256 bytes: a linha passa a exibir apenas até ~t11. Threads t12–t20 são descartadas em silêncio, justamente o intervalo que o próprio comentário diz existir ("t20 exists in this game") e que o diagnóstico precisa.
- **F-04 — APROVADO.** Os símbolos são os mesmos (`0x80056840`/`0x80056884` = `__osPiGetAccess`/`__osPiRelAccess`), e não restou nenhuma definição duplicada.
- **F-03 — APROVADO COM RESSALVA (LOW).** A análise do DEV está correta para `osEPiReadIo`/`osEPiWriteIo`, mas incompleta para `osCartRomInit`. O no-op é aceitável na prática porque os corpos crus não são o caminho executado (dispatch HLE confirmado no boot trace).

**Status geral: FAIL** (um único bloqueador: F-02 — regressão de cobertura do diagnóstico). A correção é de uma linha.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (linhas 91–95, 109–115, 117–170, 176–190, 205–229, 401–419)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/scheduler_tick.hpp` (linhas 86–91)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (linhas 1–18, 29–104)
- `lib/N64ModernRuntime/librecomp/src/pi.cpp` (linhas 264–270)
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (linhas 731–763)
- `lib/N64ModernRuntime/N64Recomp/src/symbol_lists.cpp` (linhas 55–84, 255–289)
- `disasm/linker_scripts/us/symbol_addrs_ultralib.txt` (linhas 42–43, 205–209)
- `disasm/lib/ultralib/src/io/epiread.c`, `epiwrite.c`, `cartrominit.c`
- `ghidra/aspmain/boot_libultra_trace.jsonl` (linhas 2, 49–59 e seguintes)
- `qa-reports/QA_REPORT_ps4_pc_dump_pi_noop_2026-11-30.md` (relatório anterior, como referência)

### 4. Testes executados

| ID | Teste | Objetivo | Procedimento | Resultado | Evidência |
|----|-------|----------|--------------|-----------|-----------|
| R-01 | Rastreabilidade do commit | Confirmar que o diff d0b1254→aa0285a é auditável | `git cat-file -t` e `for-each-ref`, `git log --all` | **BLOQUEADO** (commits inexistentes no repo) | Ver seção 1 |
| R-02 | Canal do PC sample | PC line em canal sem budget e taxa limitada | Leitura de `scheduler_tick.cpp:142–168` e `ps4_trace.hpp:59–98` | **APROVADO** | `psr_trace_now` em :168; budget só em `psr_trace` (ps4_trace.hpp:59–78) |
| R-03 | Taxa da linha de PC | Não inundar /data | Análise: 1 Hz (`kPcSampleEveryTicks=20`), só quando `changed` | **APROVADO** com INFO | scheduler_tick.cpp:124, 158–169 |
| R-04 | Outras linhas do monitor | Não trocadas para `now` sem taxa | Leitura de :176–190 e `pump_trace_due` (:109–115) | **APROVADO** | pump_busy/pump_ok limitados (1–8, depois 1/64) |
| R-05 | Mesmo clock para idade | `cp.ms` e `now` na mesma base | Leitura de `now_ms()` (:91–95, steady_clock) e store `ms` (:227) e tipo (`scheduler_tick.hpp:86`) | **APROVADO** com INFO (wrap de 32 bits) | `slot.ms` é `uint32_t`; OK até ~49,7 dias de uptime |
| R-06 | Formato e truncamento | `t%u=0x%08X (%llums)` correto e buffer suficiente | Aritmética de comprimento (ver §5, F-02) | **REPROVADO** | scheduler_tick.cpp:148, 163–165 |
| R-07 | Símbolos dos no-ops | `pi.cpp` e `recomp.cpp` referenciam os mesmos símbolos | Leitura de `pi.cpp:264–270`, `recomp.cpp:747–748, 761–762`, mapa de símbolos | **APROVADO** | `symbol_addrs_ultralib.txt:42–43` |
| R-08 | Duplicata removida | Não há segunda definição dos wrappers | grep `PiGetAccess` em `lib/N64ModernRuntime` | **APROVADO** | Única definição: pi.cpp:264–270 |
| R-09 | Semântica dos no-ops | Mesma semântica | Comparação dos corpos | **APROVADO** | Ambos só `LIBRECOMP_ULTRA_TRACE(ctx)`; assinatura `(uint8_t*, recomp_context*)` |
| R-10 | Localização dos call sites (F-03) | 0x80063110/0x80063518/0x80063720 são prólogos das funções | Mapa de símbolos: `osEPiReadIo=0x80063100`, `osCartRomInit=0x80063510`, `osEPiWriteIo=0x80063710` | **APROVADO** (offsets +0x10, +8, +0x10 coincidem com o primeiro statement) | symbol_addrs_ultralib.txt:205–209 |
| R-11 | Uma aquisição por operação (F-03) | Confirmar que não há E/S crua em loop protegida pelo semáforo | Leitura de `epiread.c:14–16`, `epiwrite.c:14–16`, `cartrominit.c:20–62` | **Parcial**: vale para epiread/epiwrite; **não** para osCartRomInit (ver F-03) | cartrominit.c:35–56 |
| R-12 | Caminho executado (F-03) | Os corpos crus são de fato executados? | `boot_libultra_trace.jsonl`: `osEPiReadIo_recomp`, `osEPiWriteIo_recomp`, `osCartRomInit_recomp` executam via HLE | **APROVADO** (corpos crus contornados no caminho normal) | jsonl i=1, 51–59, 284–285 |
| R-13 | Execução de build/runtime | — | Não executado (CTO já verificou o build; console não utilizado) | **NÃO EXECUTADO** | — |

Limpeza: um job de background iniciado por mim (varredura recursiva no share WSL) não pôde ser encerrado (`Stop-Process` retornou "Acesso negado"). Nenhum arquivo de produção foi alterado.

### 5. Problemas encontrados

**F-02-R (MEDIUM) — truncamento da linha `[sched] pc:` piorou; t12–t20 descartadas em silêncio**
- Arquivo/linha: `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp:148` (`char pc_line[256]`), `:152–153` (condição do loop), `:163–165` (formato com idade); emissão em `:168`.
- Descrição: cada entrada passou a ser `" t%u=0x%08X (%llums)"`: 22 chars para id de 1 dígito e idade de até 4 dígitos, 23 para id de 2 dígitos (+1 por dígito extra de idade). Cabeçalho `"[sched] pc:"` = 11 chars. Cálculo: 11 + 9×22 (t1–t9) + 23 (t10) = 232; t11 = 255 (cabe); a partir daí o `snprintf` fica com 1 byte e a entrada de t12 em diante é descartada. O loop termina por `n < sizeof`. Não há marcador de truncamento.
- Comparação com o formato anterior `" t%u=0x%08X"` (13–14 chars): ~19 threads cabiam. A idade reduziu a capacidade de ~19 para ~11 threads.
- Ênfase: o comentário em :124–125 declara `kPcSampleMaxThread = 20` ("t20 exists in this game"). Hoje o dump pode omitir t12–t20 sem qualquer aviso, exatamente as threads que o diagnóstico procura (VI loop de 43 s).
- Severidade: **MEDIUM** (perda silenciosa de dados de diagnóstico, não afeta a funcionalidade do jogo).
- Reprodução: estático. Com ≥12 threads com checkpoint e idades <10 s, a linha termina em t11 (ou antes, se as idades tiverem mais dígitos). Teste de confirmação sugerido: `snprintf` com ids 1..20 e idades de 4 dígitos, medindo o `n` final.
- Esperado: todas as threads com checkpoint aparecem, ou há marcador `…(+N)` quando truncar.
- Observado: linha termina em ~t11; t12+ ausentes e sem sinal.
- Correção sugerida (uma linha): `char pc_line[512];` (igual ao buffer de `psr_trace_now`, ps4_trace.hpp:85). Pior caso com 20 entradas de 2 dígitos de id e 5 de idade: 11 + 9×24 + 11×25 = 502 chars < 511, cabe. Alternativa: manter 256 e reduzir o formato (ex.: `t%u=%08X %llu`).

**F-03-R (LOW) — no-op de `__osPiGetAccess/RelAccess` é seguro no caminho normal, mas a justificativa do DEV é incompleta para `osCartRomInit`**
- Arquivos: `disasm/lib/ultralib/src/io/cartrominit.c:20–62`; `pi.cpp:264–270`; `recomp.cpp:745–748`.
- Descrição: `epiread.c` e `epiwrite.c` são exatamente "uma aquisição por operação" (get → raw I/O → rel, sem loop). Porém `osCartRomInit` (ramo `BUILD_VERSION >= VERSION_I_P`, que é o que casa com o offset +8 de 0x80063518) faz uma **transação multi-passo** sobre os registradores de timing do PI (salva LAT/PGS/RLS/PWD, escreve 0xFF, lê, restaura) com `WAIT_ON_IOBUSY`, e isso está entre `__osPiGetAccess` (linha 20) e `__osPiRelAccess` (linha 62). O semáforo serializa essa sequência. O no-op remove a exclusão.
- Mitigação observada: o boot trace mostra `osCartRomInit_recomp`, `osEPiReadIo_recomp` e `osEPiWriteIo_recomp` executando (jsonl i=1, 51–59, 284–285, …). Portanto os corpos crus, onde estão os call sites 0x80063110/0x80063518/0x80063720, não são o caminho normal. O risco só se materializa se um corpo cru for despachado (ausência de binding HLE) **e** houver preempção em back-edge no meio da sequência (possível em `WAIT_ON_IOBUSY`, via `g_should_yield`).
- Severidade: **LOW**.
- Esperado: a exclusão da sequência de timing do PI é preservada ou o caminho cru é inalcançável.
- Observado: o caminho cru não é executado no boot; a exclusão não é preservada se ele for.
- Correção sugerida: documentar no comentário de `pi.cpp:264` que o no-op só é seguro enquanto os HLE `osCartRomInit_recomp`/`osEPiReadIo_recomp`/`osEPiWriteIo_recomp` estiverem registrados; ou implementar contador atômico não bloqueante (como sugerido no QA anterior).

**F-05-R / INFO — o canal sem budget agora tem uso contínuo**
- Arquivos: `ps4_trace.hpp:15–17` (contrato declarado: "after the cap only explicit psr_trace_now() lines (throw paths) get through"), `scheduler_tick.cpp:168`.
- Descrição: `psr_trace_now` deixou de ser só para caminhos de exceção; a linha de PC agora é emitida a ~1 Hz enquanto qualquer thread mudar de PC (praticamente todo o tempo de jogo). Estimativa: ~250 bytes/s no pior caso, ~0,9 MB/h, ~22 MB/dia, com open/write/close por linha.
- Severidade: **INFO** (aceitável para a sessão de diagnóstico; o contrato do cabeçalho ficou desatualizado).
- Correção sugerida: atualizar o comentário do cabeçalho ou desativar a linha após o diagnóstico.

**F-02-I / INFO — wrap de 32 bits da idade**
- Arquivos: `scheduler_tick.cpp:91–95, 227`; `scheduler_tick.hpp:86`.
- `now_ms()` usa `steady_clock` (monotônico, base do clock, não epoch Unix) e `slot.ms` é `uint32_t`. A idade é correta enquanto o uptime for < 2^32 ms (~49,7 dias). Não é problema para sessões de jogo. Pendência: confirmar no PS4 que `steady_clock` não tem base enorme.
- Severidade: **INFO**.

**F-04-I / INFO — ausência de re-asserção do no-op**
- Retomada do F-06 do QA anterior: se um overlay posterior sobrescrever 0x80056840/0x80056884 em `func_map`, o no-op é perdido e o lookup volta ao interpretador. Não observado nesta auditoria.
- Severidade: **INFO**.

### 6. Riscos identificados
- **Diagnóstico incompleto (F-02-R):** a única execução de diagnóstico desta rodada pode não mostrar a thread suspeita se ela tiver id ≥12. Esse é o risco principal, e é barato de eliminar.
- **Exclusão do PI (F-03-R):** baixa probabilidade no boot atual; se o HLE de `osCartRomInit` não estiver registrado em alguma variante, pode haver corrupção de timing de PI com preempção.
- **Crescimento de /data (F-05-R):** ~0,9 MB/h enquanto a linha estiver ativa; não é crítico.
- **Rastreabilidade:** commits citados não existem no repo; o diff não pôde ser auditado, o que enfraquece a prova de "nenhuma outra linha mudou".

### 7. Recomendações
**Ao DEV:**
1. (Obrigatório) F-02-R: trocar `char pc_line[256]` por `char pc_line[512]` em `scheduler_tick.cpp:148`, ou compactar o formato. Adicionar marcador de truncamento se o buffer ainda puder estourar.
2. Confirmar o hash/branch do commit `aa0285a` (ou fazer push) para permitir o diff.
3. F-03-R: documentar em `pi.cpp:264` a dependência dos HLE `*_recomp` de `osCartRomInit`/`osEPiReadIo`/`osEPiWriteIo`.
4. Atualizar o comentário de `ps4_trace.hpp:15–17` para refletir o uso de `psr_trace_now` no PC sample.

**Ao CTO:**
- A decisão de "install+run" depende de F-02-R. Com a correção de uma linha, o run é válido. Sem ela, a rodada pode perder t12–t20 sem aviso, e o diagnóstico precisa ser refeito.
- Registrar que o commit `aa0285a` não está no repositório local, o que impede a auditoria do diff.

### 8. Status final

**FAIL**

Justificativa: F-01, F-04 e F-03 (com ressalva LOW) estão corretos. F-02 apresenta regressão de cobertura do diagnóstico (MEDIUM), que contraria o critério de aceitação do próprio commit (sample de todas as threads, incluindo t20). A correção é de uma linha.

**Recomendação: DEVOLVER ao DEV para o ajuste de buffer (F-02-R) e a confirmação do commit.** Após o ajuste, a re-verificação é apenas da linha de tamanho (sem novo build), e o install+run pode seguir.
