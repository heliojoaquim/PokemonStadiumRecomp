## QA REPORT

### 1. Identificação
- Tarefa: Auditoria rápida — PC dump por thread (T1) + HLE no-op `__osPiGetAccess`/`__osPiRelAccess` (T2)
- Componente: N64ModernRuntime (submódulo `lib/N64ModernRuntime`, branch `ps4/platform-adapters`)
- Escopo: diff `2f26713` → `d0b1254` (HEAD). Arquivos: `ultramodern/src/scheduler_tick.cpp` (PC sample em `monitor_func`) e `librecomp/src/recomp.cpp` (no-op registrado em `init()`). Itens 1–3 da solicitação. Item 4 (build) não repetido, conforme instrução.
- Data da auditoria: 2026-11-30
- Restrições respeitadas: nenhum código de produção modificado; nada executado no console PS4; sem `find /`.
- Observação de ambiente: os hashes `2f26713` e `d0b1254` não existem no repositório pai; estão no submódulo `lib/N64ModernRuntime`. Working tree do submódulo limpo (`git status` vazio), então o código auditado é exatamente o commitado.

### 2. Resumo executivo
A auditoria foi estática (leitura de código e diff), sem execução em hardware. Não há evidência de runtime para run #12/#13 no repositório; os números citados (2578 VIs, 15395 switches, 43 s) são do CTO e não foram verificados aqui.

Veredito por item:

| Item | Veredito | Severidade máxima |
|---|---|---|
| 1(a) Thread-safety do checkpoint | PASS (benigno) | MEDIUM (stale PC, ver F-02) |
| 1(b) Rate / budget do `psr_trace` | **FAIL** | **HIGH (F-01)** |
| 1(c) `g_pc_last` constant-init | PASS | — |
| 2(a) Cast, ordem e chave da entrada | PASS (com residual INFO) | INFO (F-06) |
| 2(b) Semântica do no-op | PASS WITH WARNINGS | MEDIUM (F-03, não verificado) |
| 2(c) Guard `__ORBIS__` | PASS | — |
| 3 Desktop intocado | PASS (por leitura do código) | — |

O principal problema é o item 1(b). O PC dump passa por `psr_trace`, que tem budget global de 8000 linhas e é compartilhado com `[thr] next=%d`, emitido a cada troca de contexto (`threads.cpp:619`). Com a carga da run #12 (15395 switches), o budget tende a zerar no meio da execução, e as linhas `[sched] pc:` da fase em que o diagnóstico é necessário seriam descartadas em silêncio. A correção é trocar `psr_trace` por `psr_trace_now` na linha de PC, o que é seguro porque a emissão já é limitada a 1 linha/s.

A mudança de HLE (T2) é semanticamente aceitável e consistente com o código existente, mas a justificativa do commit tem uma afirmação incorreta e há um risco de serialização não verificado.

**STATUS final: FAIL (requisito T1 não atendido; T2 PASS WITH WARNINGS).**
**Recomendação: DEVOLVER ao DEV** para correção de F-01 (e preferencialmente F-02). Depois, nova auditoria curta limitada ao diff de correção e então install+run. Não recomendo SEGUIR install+run com o código atual, pois a run #13 provavelmente não produzirá o PC dump na segunda metade.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (linhas 60–410; PC sample em 117–161; checkpoint em 81–89, 196–220, 388–410)
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (linhas 729–760)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (budget e `psr_trace` / `psr_trace_now`)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/scheduler_tick.hpp` (declaração de `ultramodern_loop_checkpoint_get`, linhas 82–92)
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (linha 619, `psr_trace` por switch)
- `lib/N64ModernRuntime/librecomp/src/overlays.cpp` (`add_loaded_function` 485–488; `init_overlays` 2002–2004 com `func_map.clear()`)
- `lib/N64ModernRuntime/librecomp/src/pi.cpp` (linhas 264–270, wrappers `__osPiGetAccess_recomp`/`__osPiRelAccess_recomp`)
- `lib/N64ModernRuntime/N64Recomp/src/symbol_lists.cpp` (linhas 297–298)
- `lib/N64ModernRuntime/N64Recomp/include/recomp.h` (`LOOKUP_FUNC`)
- `disasm/lib/ultralib/src/io/piacs.c` (semântica real de `__osPiGetAccess`/`__osPiRelAccess`)
- `generated/funcs_136.c`, `funcs_102.c`, `funcs_176.c`, `funcs_177.c`, `funcs_171.c` (call sites e labels em 0x80056840/0x80056884)
- `ghidra/aspmain/boot_libultra_trace.jsonl` (evidência de chamadas aos wrappers `_recomp` no boot)

### 4. Testes executados

**T-01 — Diff completo do commit `d0b1254` contra `2f26713`.**
- Objetivo: confirmar que as alterações são só as descritas e que não há mudanças fora de `__ORBIS__`.
- Procedimento: `git show d0b1254` no submódulo.
- Resultado: APROVADO. Duas alterações de código, ambas dentro de `#if defined(__ORBIS__)`, mais os includes `<cstdio>` (sem guard, inofensivo).
- Evidência: diff do submódulo.

**T-02 — Thread-safety do acesso a `ultramodern_loop_checkpoint_get`.**
- Objetivo: verificar corrida de dados entre guest threads (escrevem) e monitor (lê).
- Procedimento: leitura de `record_loop_checkpoint` (196–220) e `ultramodern_loop_checkpoint_get` (392–410).
- Resultado: APROVADO (benigno). Todos os campos são `std::atomic`, então não há UB. `count` é publicado com `fetch_add(release)` após os stores de `pc`, e lido com `load(acquire)`. Há leitura potencialmente torta entre campos (`pc` de uma escrita e `thread_id` de outra), mas cada slot tem um único escritor real (a própria thread), e o monitor lê apenas ids 1..20, nunca o slot 0 compartilhado. Aceitável para diagnóstico.
- Evidência: `scheduler_tick.cpp:81–89`, `196–220`, `392–410`.

**T-03 — Taxa de amostragem e budget do `psr_trace`.**
- Objetivo: verificar se a linha de PC não inunda o log nem é descartada.
- Procedimento: leitura de `ps4_trace.hpp:59–103` (budget static 8000, compartilhado; `psr_trace` retorna sem emitir quando budget ≤ 0; `psr_trace_now` não tem limite). Contagem de chamadas de `psr_trace` no runtime (6 ocorrências, 3 em código de produção: `scheduler_tick.cpp:159`, `threads.cpp:433`, `threads.cpp:619`). `threads.cpp:619` roda a cada troca de contexto.
- Resultado: **REPROVADO**. A taxa de 1 linha/s só quando algo mudou é adequada. O problema é o budget: a linha de PC é `psr_trace` (budgeted) e o budget global de 8000 é consumido também por `[thr] next=` a cada switch. Com ~15395 switches na run #12, o budget zera depois de ~8000 switches. Pela proporção da carga (15395 switches em 43 s, ~358/s em média; 8000 switches correspondem a ~22 s, assumindo taxa uniforme), isso ocorre antes da metade da run. Depois disso, `[sched] pc:` é descartado sem nenhum aviso. Não há log de run #12 no repositório para confirmar isso empiricamente; a conclusão é derivada do código e da contagem do CTO.
- Evidência: `ps4_trace.hpp:60–64` (budget e retorno), `threads.cpp:619`, `scheduler_tick.cpp:159`.

**T-04 — Constant-init de `g_pc_sample_tick` e `g_pc_last`.**
- Objetivo: confirmar ausência de inicialização dinâmica e de corrida nesses estáticos.
- Procedimento: leitura de `scheduler_tick.cpp:126–127`.
- Resultado: APROVADO. `static int ... = 0` e `static uint32_t g_pc_last[21] = {0}` são zero-init estático. Ambos são acessados apenas pela thread do monitor, então não há corrida.
- Evidência: `scheduler_tick.cpp:126–127`, `141`, `151–152`.

**T-05 — Truncamento da linha de PC.**
- Objetivo: verificar se todas as threads cabem na linha.
- Procedimento: cálculo do tamanho (`"[sched] pc:"` = 11 caracteres; cada entrada `" tN=0x%08X"` = 14 caracteres para N<10 e 15 para N≥10). `pc_line` tem 256 bytes, e `psr_trace` limita a saída a 238 caracteres (`ps4_trace.hpp:72–77`).
- Resultado: REPROVADO em caso de carga máxima. Com todas as 20 threads com checkpoint, a linha tem ~302 caracteres e é cortada; t16 em diante se perdem. Para a run atual (poucas threads ativas), não deve ocorrer. Severidade LOW.
- Evidência: `scheduler_tick.cpp:142–156`, `ps4_trace.hpp:72–77`.

**T-06 — Registro do no-op: cast, ordem e chave.**
- Objetivo: verificar que o `add_loaded_function` está no lugar certo e com a chave que o lookup usa.
- Procedimento: (a) `init_overlays()` faz `func_map.clear()` (`overlays.cpp:2002–2004`), depois `load_overlays(0x1000, ..., 1MB)`, depois `add_loaded_function` (`recomp.cpp:753–758`). Ordem correta. (b) `add_loaded_function` faz `func_map[ram] = func` sob `FuncMapWriteLock` (`overlays.cpp:485–488`). (c) Busca em `generated/`: não existe nenhum `RECOMP_FUNC` nomeado em 0x80056840 ou 0x80056884. Os corpos de 0x80056840 aparecem apenas como labels `goto` dentro de `static_5_80056860` e `static_5_80056874` (`funcs_171.c:708–709`, `836–837`), e 0x80056884 é início de função sem `RECOMP_FUNC` próprio (`funcs_171.c:965`). Ou seja, a tabela gerada realmente não tem entrada nesses vaddrs. (d) Os 35 call sites (14 para 0x80056840 e 21 para 0x80056884) usam `LOOKUP_FUNC(...)`, e portanto passam pelo `func_map` que o no-op intercepta.
- Resultado: APROVADO. A chave `int32_t` é a mesma usada pelos outros registros do mesmo arquivo.
- Evidência: `recomp.cpp:753–758`, `overlays.cpp:485–488, 2002–2004`, `funcs_136.c:28903`, `funcs_102.c:43128`, `funcs_176.c:10419`, `funcs_177.c:26`.

**T-07 — Semântica do no-op frente ao SDK.**
- Objetivo: verificar se remover o semáforo quebra algo.
- Procedimento: leitura de `disasm/lib/ultralib/src/io/piacs.c`. `__osPiGetAccess` faz `osRecvMesg(&__osPiAccessQueue, ..., OS_MESG_BLOCK)`, ou seja, é um semáforo bloqueante. `__osPiRelAccess` faz `osSendMesg(NOBLOCK)`. Ambas são `void`. Verifiquei também que `pi.cpp:264–270` já define `__osPiGetAccess_recomp` e `__osPiRelAccess_recomp` como no-op com apenas `LIBRECOMP_ULTRA_TRACE`, e que o boot trace (`boot_libultra_trace.jsonl`, i=48–49) mostra essas chamadas sendo executadas.
- Resultado: PASS WITH WARNINGS. A semântica do no-op é compatível com o que o projeto já faz nos wrappers diretos. Com PI DMA HLE síncrono, não há operação concorrente de PI a proteger. Porém:
  1. O commit diz "no other HLE wrapper", o que é incorreto (`pi.cpp:264, 268`). Isso é só documentação, mas a justificativa está errada.
  2. O bloqueio do semáforo foi removido. Ele serializava sequências de acesso ao PI entre threads. No escalonador cooperativo, uma thread pode ser preemptada em back-edge (`RECOMP_LOOP_CHECKPOINT_VRAM`), então, se os 35 call sites contiverem sequências de E/S crua de PI com loops, dois threads podem intercalar. Não identifiquei quais funções contêm esses call sites (0x80063110, 0x80063518, 0x80063720 em `funcs_176/177`), então o risco não está verificado.
  3. Como lado positivo, remover o bloqueio também elimina um possível deadlock.
- Evidência: `disasm/.../piacs.c:12–24`, `pi.cpp:264–270`, `boot_libultra_trace.jsonl:49–50`.

**T-08 — Guards `__ORBIS__` e desktop intocado.**
- Objetivo: confirmar que nada do PC dump nem do no-op é compilado no desktop.
- Procedimento: leitura de `recomp.cpp:731–760` e `scheduler_tick.cpp:102, 124–128, 137–161`.
- Resultado: APROVADO. O no-op (`orbis_pi_access_noop`), o registro e a amostragem de PC estão dentro de `#if defined(__ORBIS__)`. O `psr_trace` do desktop é no-op (`ps4_trace.hpp:103`). A única parte fora do guard é `#include <cstdio>`, inofensiva.
- Evidência: `recomp.cpp:731–758`, `scheduler_tick.cpp:102–128`.

**T-09 — Execução em hardware / compilação ORBIS / execução de testes automatizados.**
- Resultado: NÃO EXECUTADO. Não há evidência de execução neste ambiente. Não compilei os arquivos. Não houve testes unitários para o monitor nem para o no-op. A verificação de build do CTO (`ninja -n`) é apenas um dry-run e não prova que `scheduler_tick.cpp` e `recomp.cpp` compilam com o toolchain ORBIS. Não repeti o item 4, mas registro a limitação.

### 5. Problemas encontrados

**F-01 — PC sample emitido por `psr_trace` (budgeted) e descartado após o budget zerar.**
- Severidade: **HIGH**
- Arquivo e linha: `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp:159` (chamada); `ps4_trace.hpp:60–64` (budget); `ultramodern/src/threads.cpp:619` (consumo por switch).
- Como reproduzir: rodar o mesmo workload da run #12 (≥ 8000 trocas de contexto) e contar as linhas `[sched] pc:` no `/data/psr_boot_trace.log`. Ou, em código: o budget é `static std::atomic<int> b{8000}` e decrementa a cada `psr_trace`, incluindo `[thr] next=` por switch.
- Esperado: linhas `[sched] pc:` durante toda a run, sempre que alguma thread mudar de PC.
- Observado (por leitura de código): depois de ~8000 `psr_trace` no processo, toda linha de PC é descartada em silêncio. Com 15395 switches na run #12, a segunda metade da run não teria PC dump. Isso impede o objetivo de T1 (nomear a função da t1 estacionada e dos threads girando na run #13).
- Correção sugerida (não aplicada): usar `psr_trace_now` na linha de PC. A taxa já é limitada a 1 linha/s e só quando algo muda (~250 bytes/s no pior caso, ~0,9 MB/h). Alternativa: tirar `[thr] next=` do budget.

**F-02 — PC amostrado é o último back-edge, sem considerar idade; `ms` ignorado.**
- Severidade: **MEDIUM**
- Arquivo e linha: `scheduler_tick.cpp:147–156` (o campo `cp.ms` existe na struct, `scheduler_tick.hpp:82–88`, mas não é usado).
- Como reproduzir: uma thread que parou de executar loops (ex.: bloqueada em `osRecvMesg`) mantém o último `pc` gravado indefinidamente, e a amostra não muda, então não é impressa.
- Esperado: indicar se o PC é recente ou antigo, para não atribuir a função errada a uma thread parada. A t1 é justamente a thread estacionada; seu PC pode apontar para um loop anterior à parada.
- Observado: nenhuma indicação de idade. O código usa `cp.pc` cegamente.
- Correção sugerida: imprimir a idade (`now_ms() - cp.ms`) por thread, por exemplo `t1=0x…(age=12s)`, ou só reportar threads com `age < 2000 ms`.

**F-03 — Remoção do bloqueio do semáforo PI, sem verificação dos call sites.**
- Severidade: **MEDIUM** (risco não verificado; não é falha confirmada)
- Arquivo e linha: `recomp.cpp:753–758`; semântica em `disasm/lib/ultralib/src/io/piacs.c`; call sites em `generated/funcs_176.c` e `funcs_177.c` (ex.: 10419, 26).
- Como reproduzir: não reproduzido. Hipótese: duas threads executando sequências de E/S de PI entrelaçadas por preempção em back-edge.
- Esperado: exclusão mútua do PI preservada pelo semáforo.
- Observado: o no-op não tem exclusão mútua. Mitigação parcial: PI DMA é HLE síncrono (`pi.cpp`).
- Correção sugerida: identificar as funções que contêm 0x80063110, 0x80063518 e 0x80063720 e confirmar que não executam E/S crua de PI em loop. Se executarem, implementar o semáforo sem bloqueio (contador atômico) em vez de no-op puro.

**F-04 — Justificativa do commit contém afirmação incorreta.**
- Severidade: **LOW**
- Arquivo e linha: mensagem do commit `d0b1254` ("no other HLE wrapper") e `recomp.cpp:732–739`.
- Observado: `pi.cpp:264–270` já define wrappers `_recomp` para os mesmos dois símbolos, também como no-op. O comportamento é consistente, mas a documentação está errada, e isso importa porque sugere que o caminho de wrapper estava ausente, quando na verdade ele não é alcançado pelo `LOOKUP_FUNC`.
- Correção sugerida: corrigir o comentário em `recomp.cpp` para citar `pi.cpp`, e explicar por que o wrapper existente não é alcançado pelo lookup.

**F-05 — Linha de PC truncada com muitas threads.**
- Severidade: **LOW**
- Arquivo e linha: `scheduler_tick.cpp:142` (`pc_line[256]`), `ps4_trace.hpp:72–77` (corte em 238).
- Observado: com todas as 20 threads com checkpoint, a linha passa de 238 caracteres, e t16 em diante se perdem (inclusive t20, que o comentário diz existir).
- Correção sugerida: reduzir o formato (ex.: `t%u=%08X`) ou aumentar o buffer e usar `psr_trace_now`.

**F-06 — Entrada do no-op pode ser apagada por rotinas de evicção.**
- Severidade: **INFO**
- Arquivo e linha: `overlays.cpp` (`func_map.erase` em evicção/fragment-unregister, ex.: linhas 1035–1057, 1187, 1221, 1573–1588).
- Observado: se uma seção/overlay posterior cobrir 0x80056840 e for desregistrada, a entrada do no-op pode ser apagada e o lookup volta a cair no interpretador. Não observado; não há re-asserção.
- Correção sugerida: re-registrar o no-op após cada `load_overlays`/evicção, ou um probe periódico de `func_map[0x80056840]` (já existe `probe_func_map_entry`).

**F-07 — Thread-safety benigna, registrada por completude.**
- Severidade: **INFO**
- Observado: leituras de campos atômicos são individualmente seguras; leituras cruzadas podem misturar campos de escritas diferentes. Aceitável para diagnóstico.

### 6. Riscos identificados
- **Perda silenciosa do diagnóstico (F-01):** o risco principal. A run #13 pode não produzir o PC dump na parte da run em que é necessário, e a equipe pode concluir erroneamente que as threads não mudaram de PC.
- **Atribuição errada de função (F-02):** um PC antigo de t1 pode levar a investigar o código errado.
- **Serialização de PI (F-03):** se os call sites contiverem E/S crua de PI em loop, a remoção do semáforo pode causar corrupção de estado de PI ou comportamento não determinístico. Não verificado.
- **Erro de documentação (F-04):** pode levar o próximo engenheiro a acreditar que não existe wrapper HLE para esses símbolos.
- **Entrada apagada (F-06):** possível retorno ao interpretador com bytes crus, que é exatamente a causa do bug original.
- **Build não confirmado:** a verificação do CTO foi dry-run; a compilação ORBIS dos dois arquivos não foi evidenciada.

### 7. Recomendações

**Ao DEV (obrigatório antes de instalar):**
1. Corrigir F-01: trocar `psr_trace("%s", pc_line)` por `psr_trace_now(...)` em `scheduler_tick.cpp:159`. Opcionalmente, tirar `[thr] next=` do budget.
2. Corrigir F-02: incluir a idade da amostra (`now_ms() - cp.ms`) na linha de PC.
3. Corrigir F-05 (se mantiver 20 threads): encurtar o formato da linha.
4. Corrigir F-04: ajustar o comentário em `recomp.cpp` e a mensagem do commit.

**Ao DEV (antes da run #13, verificação):**
5. Identificar as funções em 0x80063110, 0x80063518 e 0x80063720 e confirmar que não fazem E/S crua de PI em loop (F-03). Se fizerem, implementar semáforo sem bloqueio.
6. Confirmar que a compilação ORBIS de `scheduler_tick.cpp` e `recomp.cpp` foi feita de fato (não apenas `ninja -n`).

**Ao CTO:**
7. Devolver o commit ao DEV com F-01 como bloqueio. Após a correção, pedir uma auditoria curta limitada ao diff de correção.
8. Para a run #13, pedir o log completo `/data/psr_boot_trace.log` e confirmar que há linhas `[sched] pc:` ao longo de toda a run. Se não houver, a hipótese de budget (F-01) está confirmada e o diagnóstico precisa ser refeito.
9. Considerar um probe de `func_map[0x80056840]` (F-06) em run longa, para confirmar que a entrada do no-op não é apagada.

### 8. Status final

**FAIL**

Justificativa: o requisito T1 (PC dump que nomeia as funções girando na run #13) não está atendido. O `psr_trace` com budget global compartilhado com `[thr] next=` por switch tende a silenciar as linhas de PC na metade da run. O T2 (no-op de `__osPiGetAccess`/`__osPiRelAccess`) é aceitável e teria o status PASS WITH WARNINGS isoladamente, com o risco F-03 pendente de verificação.

**Recomendação de encaminhamento: DEVOLVER ao DEV** para corrigir F-01 (obrigatório) e F-02 (recomendado). Não seguir para install+run com o código atual. Após a correção, reauditar apenas o diff de correção; depois, install+run.
