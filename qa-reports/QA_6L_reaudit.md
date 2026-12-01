## QA REPORT

### 1. Identificação
- Tarefa: Re-auditoria das correções do lote 6.L (C2, C3a, C3b, C4, C6a, C6b, C6c, Build) após QA anterior = FAIL
- Componente: Runtime N64ModernRuntime (`ultramodern/src/threads.cpp`, `ultramodern/src/mesgqueue.cpp`, `ps4_game/ps4_thread_wrap.cpp`, vendored `thirdparty/concurrentqueue/lightweightsemaphore.h`)
- Escopo: SOMENTE as 8 correções listadas pelo CTO. Não houve auditoria geral do port.
- Commits: runtime `eab227c` + `dd60230` (branch ps4/platform-adapters); principal `0c26595` + `c6a3e05` (branch ps4/phase-5.3)
- Data da auditoria: 2026-11-30

> **Limitação de ambiente (afeta o escopo):** o tool `shell` ficou indisponível durante a sessão (erro `failed to spawn pwsh.exe: Acesso negado`), desde a 4ª chamada. Consequências:
> - **Não foi possível rodar `ninja`** (item 8) nem `nm`/`llvm-nm` por objeto (verificação de `__cxa_guard*`).
> - **Não foi possível ler os diffs de `c6a3e05`/`0c26595` via git**. O item C2 foi avaliado no arquivo da working tree (`ps4_game/ps4_thread_wrap.cpp`), não no diff do commit.
> - Os diffs do runtime (`eab227c`, `dd60230`) foram lidos via `git show` antes da queda do shell e conferidos contra os arquivos atuais.
> - `git status` do runtime antes da queda: apenas `m N64Recomp` (submódulo). Nenhuma alteração não commitada no runtime, inclusive em `thirdparty/`.

---

### 2. Resumo executivo

**Veredicto geral: FAIL.** Recomendação: **DEVOLVER ao DEV. NÃO instalar/executar no console ainda.**

Motivo principal: as duas correções centrais de C6 não cumprem o que o relatório do DEV afirma.
- C6a afirma que um semáforo quebrado vira "spin VISÍVEL". Isso é falso para o lado que sinaliza (`signal()` faz `while (sem_post(...) == -1);`, sem log e sem limite) e para os loops internos de `waitWithPartialSpinning`, que também giram sem log. Além disso, o spin não tem limite, então a falha vira hang, não crash diagnosticável.
- C6c afirma que o detector cobre todos os handoffs. O caminho de `osDestroyThread` sinaliza sem liberar o baton, e a thread destruída então libera o baton que pertence ao destruidor, ainda em execução. O detector fica cego (falso negativo) nesse caminho.

Evidência positiva relevante: o trace7 real (`logs/console/trace7/gate_log_20261130_005311.txt`, linhas 47 e 50) mostra `[thr] start id=4` **antes** de `[thr] host created id=4`. Como `psr_trace` faz open+write+close síncronos e a sequência no código exige que o host registre "host created" antes de sinalizar `initialized`, a única explicação é que `initialized.wait()` **retornou sem o sinal**, ou seja, retornou `false`. Isso sustenta a hipótese de C6 com evidência de hardware, não só teórica. A causa do errno ainda é desconhecida: é o que a próxima execução deve revelar.

Resultado por item:

| # | Item | Veredicto | Severidade máx. |
|---|---|---|---|
| 1 | C2 fallback de affinity | PASS | — |
| 2 | C3a invariante do trace | PASS com WARNING (identidade incompleta) | MEDIUM |
| 3 | C3b RAII BlockedRecvGuard | PASS | — |
| 4 | C6a handoff_wait (loop infinito) | FAIL | HIGH |
| 5 | C6b EINTR / sem_init / NDEBUG | Análise do wrapper CORRETA; pendência sem_init NÃO implementada | MEDIUM |
| 6 | C6c detector de baton | (a) PASS; (b) PASS com WARNING; (c) FAIL | MEDIUM |
| 7 | C4 higiene do trace | PASS | — |
| 8 | Build / eboot / strings / nm | BLOCKED (parcial) | — |

---

### 3. Arquivos analisados
- `lib/N64ModernRuntime/ultramodern/src/threads.cpp` (leitura completa, linhas 1–613)
- `lib/N64ModernRuntime/ultramodern/src/mesgqueue.cpp` (linhas 20–45, 595–640; diff de `dd60230`)
- `lib/N64ModernRuntime/ultramodern/src/scheduling.cpp` (1–72)
- `lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp` (150–289)
- `lib/N64ModernRuntime/ultramodern/src/ultrainit.cpp` (20–43)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ps4_trace.hpp` (1–100)
- `lib/N64ModernRuntime/ultramodern/include/ultramodern/ultramodern.hpp` (20–31)
- `lib/N64ModernRuntime/thirdparty/concurrentqueue/lightweightsemaphore.h` (1–425 em trechos: 1–38, 166–265, 265–425)
- `ps4_game/ps4_thread_wrap.cpp` (120–209)
- `ps4-game-build/CMakeCache.txt` (flags Release, `-DNDEBUG`, target `freebsd12`)
- `ps4-game-build/ps4_game.oelf` e `ps4-game-build/eboot.bin` (busca de strings / sha256)
- `logs/console/trace7/gate_log_20261130_005311.txt` (1–58)
- Não lidos (fora do escopo ou indisponível): `docs/reference/conker-ps4/` (INDEX.md, port_ps4_fileat.cpp, port_ps4_crashlog.cpp), `mesgqueue.cpp` restante, diffs de `c6a3e05`/`0c26595`.

---

### 4. Testes executados

Todos os testes são de inspeção estática e análise de trace. **Nenhum teste dinâmico ou build foi executado** (shell indisponível; console não usado, conforme instrução).

**T1 — C2: fallback de affinity não reaplica máscara vazia**
- Objetivo: confirmar que `real_mask == 0` nunca é reaplicada.
- Procedimento: leitura de `ps4_thread_wrap.cpp:157–177`.
- Resultado: **APROVADO.** `real_mask` é inicializado em 0 (linha 160). Se `scePthreadGetaffinity` falhar, o valor fica 0 e o ramo `if (real_mask == 0)` (linha 167) só loga. A reaplicação ocorre apenas no `else` (linha 172).
- Evidência: `ps4_thread_wrap.cpp:160–175`. Trace7 linha 2 mostra `setaffinity(0x7F) failed: -2147352575` (0x80020001, EINVAL), coerente com a causa documentada (SFO ATTRIBUTE=0 → 6 cores, creator 0x3F).
- Observação: o fallback é intencionalmente no-op, não corrige a affinity. A correção real é o SFO, que não foi auditado aqui.

**T2 — C3a: invariante do trace (contagem de parked)**
- Objetivo: verificar a aritmética do throw line e se a identidade é completa.
- Procedimento: análise de `threads.cpp:321–344` e `mesgqueue.cpp:31–52`, `:617–623`; trace de contagem por caminho.
- Resultado: **Aritmética APROVADA; identidade INCOMPLETA** (ver QA-6L-03).
  - Quando o throw ocorre dentro de `do_recv`, o guard já está ativo: `parked` inclui o thrower, `self_parked = 1`, `parked_excl_self = parked - 1`. Correto.
  - Quando o throw ocorre no fim de uma thread (`run_game_thread:430–432`), `self_parked = 0` e `exited` ainda não foi incrementado. Correto.
  - A identidade `started - exited - 1 == parked_excl_self` **não vale** em dois casos reais (QA-6L-03).

**T3 — C3b: RAII do BlockedRecvGuard**
- Objetivo: decremento em todos os caminhos de saída.
- Procedimento: escopo do guard em `mesgqueue.cpp:608–624`.
- Resultado: **APROVADO.** O guard vive dentro do corpo do `while`. Ele é destruído em: retorno normal de `run_next_thread_and_wait` (wake), unwind por `thread_terminated` (destroy durante park) e throw `NoRunnable`. O `tls_parked_on_recv` é zerado no destrutor. Não há nesting possível na mesma thread.

**T4 — C6a: `handoff_wait` (loop infinito como diagnóstico)**
- Objetivo: verificar se o spin é de fato visível e limitado.
- Procedimento: análise de `threads.cpp:106–120`, `lightweightsemaphore.h:243–254` (signal), `:276–310` (waitWithPartialSpinning), `:333–340`.
- Resultado: **REPROVADO.** Ver QA-6L-01.
  - O `false` do `wait()` restaura o contador corretamente (CAS em `lightweightsemaphore.h:307–308`, `:338–339`). Retentar é seguro (nenhum token é consumido). Isso é positivo.
  - Porém o lado que sinaliza, `signal()` (`:245`, `:252`), faz `while (sem_post(...) == -1);`. Se `sem_post` falhar de forma persistente, a thread que sinaliza gira **sem nenhum log**, antes que qualquer waiter chegue a `handoff_wait`.
  - Os loops internos de `waitWithPartialSpinning` (`:302–309` e `:333–340`) giram **sem retorno e sem log** quando `oldCount >= 0 && try_wait()` falha de forma repetida. Isso ocorre quando um signal incrementou o contador e o sem está quebrado. O log de `handoff_wait` nunca é alcançado nesse caminho.
  - Não há limite de tentativas nem abort. Sob falha persistente, o resultado é hang sem dump, não crash com crash handler.

**T5 — C6b: wrapper EINTR e hipótese do sem_init sob NDEBUG**
- Objetivo: confirmar o wrapper vendorizado e a hipótese do DEV.
- Procedimento: `lightweightsemaphore.h:168–255` (ramo `__unix__`), `CMakeCache.txt` (CMAKE_BUILD_TYPE=Release, CMAKE_CXX_FLAGS_RELEASE=`-O3 -DNDEBUG`), inicialização de `UltraThreadContext` (`ultramodern.hpp:24–28`).
- Resultado:
  - **Wrapper CORRETO:** `wait()` (`:194–202`) faz `do { sem_wait } while (rc==-1 && errno==EINTR); return rc == 0;`. EINTR é tratado internamente, então `false` é uma falha não-EINTR.
  - **Ramo ativo no PS4:** o target é `--target=x86_64-pc-freebsd12-elf`, então `__unix__` está definido e o ramo `:168` é o compilado. Confirmado.
  - **Assert removido:** `assert(rc == 0)` (`:185`) é removido por `-DNDEBUG` (Release). O `(void)rc` (`:186`) descarta o código de erro. Confirmado.
  - **Hipótese do sem_init, avaliação:** plausível mecanicamente, mas o valor inicial é **0** (`UltraThreadContext` usa `LightweightSemaphore(0)` por default). Um `sem_init(…, 0)` só falharia por motivo de plataforma (ENOSYS/EINVAL), não por valor. Não há evidência de falha. Ainda assim, a falha seria silenciosa.
  - **Pendência do DEV NÃO implementada:** `lightweightsemaphore.h` não foi alterado (working tree limpa para `thirdparty/`). O `rc` continua descartado.

**T6 — C6c: detector de baton**
- Objetivo: (a) ordem release/signal, (b) cmpxchg e token, (c) cobertura dos claims.
- Procedimento: análise de todos os sites de `running.signal()`, `running.wait()`, `initialized.signal()`, `initialized.wait()` (grep em `lib/N64ModernRuntime`), além de `baton_claim`/`baton_release` (`threads.cpp:65–120`, `:302–311`, `:314–359`, `:377–440`, `:519–539`).
- Resultado:
  - **(a) Ordem release-antes-de-signal: CORRETA.** Liberar antes de sinalizar evita falso positivo (se o alvo reivindicasse antes do release, o release o sobrescreveria). Não abre janela de execução dupla que o detector deixe passar silenciosamente *no caminho de handoff*. Limitação: o detector só verifica claim contra owner, então um liberador que continue executando guest code após o signal não é detectado (QA-6L-09).
  - **(b) cmpxchg: CORRETO para o protocolo.** `compare_exchange(expected=-1 → me)` com `expected==me` tratado como re-claim. Token = `OSThread->id` (inteiro atribuído pelo jogo): **não é único por construção** e id `-1` faz o claim ser pulado em silêncio (`baton_self_id`, linhas 69–75). ABA só se ids forem reutilizados entre threads vivas, improvável mas não garantido (QA-6L-05).
  - **(c) Cobertura de claims: INCOMPLETA.**
    - Claims existentes: `wait_for_resumed` (linha 288, após o check de destroy) e entry do corpo (linha 408). Esses cobrem `resume_thread_and_wait`, `run_next_thread_and_wait`, `osStopThread`, `swap_to_thread`, `yield_to_any_queued` (scheduler_tick:276) e o start de cada thread.
    - **Release sem handoff correspondente:** `osDestroyThread` sinaliza `target_ctx->running.signal()` (linha 537) **sem** `baton_release()`. A thread destruída acorda, lança `thread_terminated`, cai no else de `run_game_thread` (linhas 418–424) e chama `baton_release()` (linha 423), **sobrescrevendo o owner do destruidor, que continua executando** (QA-6L-02).
    - Thread primordial (`set_main_thread`, `ultrainit.cpp:34`): nunca reivindica. Após `osStartThread` vindo de fora, o trace mostra `[boot] entrypoint returned` logo em seguida (trace7 linha 27), sugerindo que não há guest code depois. Risco baixo (QA-6L-07).

**T7 — C4: trace7 sem os campos novos**
- Objetivo: confirmar que o trace analisado é anterior ao lote 6.L.
- Procedimento: `grep` por `created=|parked_recv|baton|handoff wait false|body enter` em `logs/console/trace7/` e leitura de `gate_log_20261130_005311.txt`.
- Resultado: **APROVADO.** Nenhuma ocorrência dos campos novos. Os 4 throws (linhas 36, 46, 54, 58) usam o formato antigo `blocked_thread=N (every guest thread is parked)`. A afirmação do DEV está correta. Esse trace também é a evidência de C6 (ver seção 2).

**T8 — Build, eboot, strings, `__cxa_guard`**
- Objetivo: confirmar o artefato.
- Procedimento:
  - `ninja -C ps4-game-build ps4_game`: **NÃO EXECUTADO** (shell indisponível).
  - sha256 de `eboot.bin`: executado no início da sessão → `39ac22319122e22e06ab209f0cdc6ed945927059a896c2356ee8be2de4f00638`. **Confere** com o esperado.
  - sha256 de `ps4_game.oelf` → `d8459e253545bdd8c21735122e8408960a7e290a9331d4927ea0fb619292ea24` (sem referência de comparação fornecida).
  - Strings (grep no `ps4_game.oelf`): `[baton] VIOLATION owner=%d new=%d site=%s count=%d` ✓, `[thr] body enter id=%d` ✓, `parked_excl_self` ✓ (no THROW NoRunnable), `[thrw] handoff wait false: site=%s attempt=%d errno=%d count=%d` ✓.
  - `__cxa_guard*`: presentes no binário inteiro (`__cxa_guard_acquire/release/abort` aparecem em tabelas de símbolos/imports). A verificação **por objeto tocado** (`llvm-nm`) **NÃO foi feita**. Presença no binário não prova ausência nos objetos alterados.
- Resultado: **BLOCKED (parcial).** Strings e sha confirmados; build limpo e verificação de guards não executados.

---

### 5. Problemas encontrados

**QA-6L-01 — Spin de `handoff_wait` não é visível em todos os caminhos de falha; sem limite de tentativas**
- Severidade: **HIGH** (condicional a semáforo quebrado, que é justamente o que se quer diagnosticar)
- Arquivos e linhas:
  - `threads.cpp:106–120` (`handoff_wait`, loop `while (!sem.wait())` sem limite)
  - `lightweightsemaphore.h:245` e `:252` (`while (sem_post(&m_sema) == -1);`, sem log e sem limite, no lado que sinaliza)
  - `lightweightsemaphore.h:302–309` e `:333–340` (loops internos que podem girar sem retorno, sem log)
- Como reproduzir (análise): assumir `sem_post` falhando de forma persistente. O primeiro `signal()` que tiver waiter entra em `while (sem_post==-1)` e nunca retorna. Nenhum log é emitido, nenhum `handoff_wait` é alcançado.
- Resultado esperado: falha de semáforo gera diagnóstico (log com errno) e termina em crash com dump (crash handler v3 de `dcf56e4`), ou no mínimo log periódico em todo caminho de spin.
- Resultado observado: spin silencioso no signal; spin silencioso dentro de `wait()`; spin com log apenas no `handoff_wait`, sem fim.
- Resposta à pergunta do CTO: **o loop infinito NÃO é aceitável como diagnóstico no formato atual.** Ele troca "execução concorrente silenciosa" por "hang silencioso", que é pior para diagnóstico porque não gera o ring dump nem o stack dump. O risco de spin eterno em produção **não está tratado**.
- Recomendação: limite de tentativas consecutivas (ex.: N=10^5 ou por tempo); ao atingir, `psr_trace_now` de linha final com errno e `abort()` para acionar o crash handler. Aplicar a mesma regra a `signal()` (checar o retorno de `sem_post` e logar/abortar).

**QA-6L-02 — `osDestroyThread` sinaliza sem liberar o baton; o liberador da thread destruída sobrescreve o owner do destruidor**
- Severidade: **MEDIUM** (falso negativo no detector; quebra o contrato "release antes de todo signal"). Não há evidência de execução de guest code concorrente por esse caminho, pois a thread destruída só executa host code (unwind + cleanup).
- Arquivos e linhas:
  - `threads.cpp:534–538` (`osDestroyThread`: `t->context = nullptr; target_ctx->running.signal();`, **sem** release)
  - `threads.cpp:418–424` (else de `run_game_thread`: `baton_release()` na linha 423)
  - `threads.cpp:282–284` (`wait_for_resumed`: re-entra em `osDestroyThread` e lança)
- Como reproduzir: thread A (com baton) destrói thread B parada em `osRecvMesg`. A continua executando. B acorda, lança `thread_terminated`, cai em `run_game_thread:418`, libera (`baton_release`, linha 423). `g_baton_owner` vira -1 enquanto A ainda roda.
- Resultado esperado: o owner permanece A até A fazer seu próprio handoff; a thread destruída nunca altera o baton.
- Resultado observado: owner zerado por B durante a execução de A; a próxima claim de outra thread não gera VIOLATION mesmo se A continuar rodando.
- Nota: o raciocínio do DEV ("este caminho não faz handoff, então precisa liberar") está incorreto. A destruição por `osDestroyThread` a partir de A **não é um handoff**, então nem o signal nem o release deveriam ocorrer do lado de B. Ou o destruidor entrega o baton (release+signal+espera) ou a thread destruída não toca o baton.

**QA-6L-03 — Identidade do trace (C3a) não é um censo completo de threads**
- Severidade: **MEDIUM** (o próprio DEV usa esse identity para classificar "lost handoff"; a classificação fica errada)
- Arquivos e linhas:
  - `threads.cpp:436` (`g_thr_exited++` incondicional, inclusive para thread destruída antes de start)
  - `threads.cpp:405–425` (caminho destroyed-before-start incrementa exited sem ter incrementado started)
  - `threads.cpp:512` (`osStopThread` → `run_next_thread_and_wait`; thread parada fica viva, em `started`, **fora** de `parked_recv`)
- Como reproduzir (análise): (i) criar uma thread, destruí-la antes de `osStartThread`: `exited` aumenta, `started` não → `started - exited - 1` fica 1 abaixo do real → gap negativo. (ii) Uma thread em `osStopThread` está viva e não aparece em `parked_recv` → gap positivo, lido como "lost handoff".
- Resultado esperado: a identidade vale para todos os estados de thread, ou os caminhos excluídos são contados.
- Resultado observado: a identidade falha nos dois casos acima.
- Recomendação: incrementar `exited` apenas se `started` tiver sido incrementado (ou contar `created` no denominador), e contar threads em `osStopThread` no mesmo censo.

**QA-6L-04 — Pendência de C6b não implementada: `rc` de `sem_init` descartado em Release**
- Severidade: **MEDIUM** (diagnóstico: uma falha de sem_init fica invisível; a causa raiz de C6 continua não determinada)
- Arquivo e linhas: `thirdparty/concurrentqueue/lightweightsemaphore.h:184–186` (`int rc = sem_init(...); assert(rc == 0); (void)rc;`). `CMakeCache.txt`: `CMAKE_CXX_FLAGS_RELEASE=-O3 -DNDEBUG`, `CMAKE_BUILD_TYPE=Release`.
- Como reproduzir: confirmado que o assert é removido em Release. Não há como observar `rc` de `sem_init` sem alterar o vendored.
- Resultado esperado: falha de `sem_init` gera log com errno (ou aborta).
- Resultado observado: falha engolida.
- Nota: como o valor inicial é 0, a probabilidade é baixa. Mas a pendência foi declarada pelo próprio DEV e continua aberta. Recomendação: um teste de sanidade no boot (criar LightweightSemaphore(0), `signal()`, `wait()` deve retornar true; logar errno em falha) resolve sem mexer no vendored.

**QA-6L-05 — Token do baton não é único por construção**
- Severidade: **LOW**
- Arquivo e linhas: `threads.cpp:65` e `:69–75` (`baton_self_id` retorna `OSThread->id`, `int`), `:81–100` (`baton_claim`).
- Como reproduzir: se o jogo reutilizar um `OSId` entre threads vivas, `expected == me` aceita o re-claim e a violação é silenciosa. Se o id for `-1` (0xFFFFFFFF), `baton_claim` retorna sem claim.
- Resultado esperado: token único por thread viva (ponteiro de `OSThread` ou de `UltraThreadContext`).
- Recomendação: usar o endereço do `UltraThreadContext` (ou do `OSThread`) como token.

**QA-6L-06 — Evidências de C6 (`[thr] body enter`, `[thr] start`, `[thr] host created`) usam `psr_trace` com orçamento**
- Severidade: **LOW**
- Arquivos e linhas: `threads.cpp:381`, `:407`, `:447`, `:472` (usam `psr_trace`); `ps4_trace.hpp:29–30` (`budget` = 8000) e `:60–64` (corte silencioso ao zerar).
- Como reproduzir: após 8000 chamadas de `psr_trace`, essas linhas somem sem aviso. A ordem "start antes de host created" (evidência de C6) pode simplesmente não aparecer numa run longa, produzindo falso negativo.
- Resultado esperado: linhas usadas como prova de invariante usam `psr_trace_now` ou têm orçamento reservado.
- Recomendação: promover as linhas de handoff (`body enter`, `start`, `host created`) para `psr_trace_now`, ou reservar orçamento para elas.

**QA-6L-07 — Thread primordial sem claim (cobertura)**
- Severidade: **INFO** (risco baixo; trace7 mostra `entrypoint returned` logo após o start)
- Arquivo e linhas: `ultrainit.cpp:34` (`set_main_thread`), `threads.cpp:442–465` (`osStartThread` externo).
- Recomendação: confirmar que o host primordial não executa guest code após o primeiro `osStartThread`. Se executar, adicionar claim.

**QA-6L-08 — NoRunnable lançado no fim de uma thread escapa do `std::thread` (pré-existente)**
- Severidade: **INFO** (não é regressão do lote 6.L)
- Arquivo e linhas: `threads.cpp:430–432` (`run_next_thread` fora de try); `:412–416` (try só cobre o corpo).
- Resultado: throw não capturado → `std::terminate`. O throw line ainda é emitido, então o diagnóstico funciona, mas o processo morre pelo terminate handler.

**QA-6L-09 — Limitação do detector: releaser que continua executando não é detectado**
- Severidade: **INFO** (limitação de design, não bug)
- Arquivo e linhas: `threads.cpp:302–311`, `:314–358`. Entre `baton_release()` e o claim do alvo, `owner == -1`, então um liberador que siga executando guest code não gera VIOLATION.
- Recomendação: documentar que o detector verifica apenas claims concorrentes, e não execução pós-handoff.

**Evidência a favor de C6 (não é problema)**
- `logs/console/trace7/gate_log_20261130_005311.txt` linhas 47 (`start id=4`) e 50 (`host created id=4`): ordem incompatível com `initialized.wait()` bem-sucedido. Indica `wait()` retornando `false` sem sinal. Essa é a primeira evidência de hardware de que o caminho de `false` ocorre de fato. Causa do errno: desconhecida (o log novo deve revelar).

---

### 6. Riscos identificados
- **Hang silencioso em produção/console** (QA-6L-01): sob semáforo quebrado, o processo trava sem dump, sem ring e sem crash handler. Impacto: a run de diagnóstico não produz a evidência que deveria produzir, justamente no cenário que se quer diagnosticar.
- **Detector de baton cego no destroy** (QA-6L-02): VIOLATIONs reais nesse caminho ficam invisíveis, e a própria evidência de exclusividade enfraquece.
- **Conclusões erradas sobre lost handoff** (QA-6L-03): o próximo analista pode atribuir a um handoff perdido o que é apenas thread em `osStopThread` ou thread destruída antes de start.
- **Falha de sem_init invisível** (QA-6L-04): se houver causa de plataforma, o sintoma aparece como false no wait, sem o motivo.
- **Confiança indevida nos logs de handoff** (QA-6L-06): ausência de linha pode ser orçamento esgotado, não ausência de evento.
- **Não verificado**: build limpo, `llvm-nm` por objeto (`__cxa_guard`), diff de `c6a3e05`/`0c26595`, SFO. Se algum deles estiver errado, nenhuma conclusão sobre o binário é válida até reexecutar.

---

### 7. Recomendações

**Ao DEV (antes de nova execução no console):**
1. **QA-6L-01:** colocar limite em `handoff_wait` (tentativas ou tempo). Ao estourar, `psr_trace_now` com errno e `abort()` para o crash handler. Checar o retorno de `sem_post` em `signal()` (vendored: via wrapper local no mínimo) e logar/abortar. Remover a afirmação de "spin visível" do commit, ou torná-la verdadeira.
2. **QA-6L-02:** em `osDestroyThread`, ou (i) não sinalizar uma thread parada que não será retomada pelo baton, ou (ii) tratar o destroy como handoff (release + signal + o destruidor reivindica de volta). Em qualquer caso, remover `baton_release()` do else de `run_game_thread` (linha 423) ou torná-lo condicional a ter sido o próprio dono.
3. **QA-6L-03:** corrigir o censo (`exited` só se `started`; contar `osStopThread`) ou documentar a identidade como válida apenas para park via `do_recv`.
4. **QA-6L-04:** adicionar teste de sanidade do semáforo no boot, logando errno em falha.
5. **QA-6L-05/06:** token por ponteiro; promover linhas de handoff para `psr_trace_now`.
6. **Rebuild obrigatório** após as correções: `ninja -C ps4-game-build ps4_game` limpo, sha256 do eboot novo registrado, strings conferidas, `llvm-nm` por objeto tocado (0 `__cxa_guard*`).

**Ao CTO:**
1. **Não instalar o eboot 39ac…** para a próxima execução enquanto QA-6L-01 e QA-6L-02 estiverem abertos. A run não produziria evidência confiável no cenário de falha.
2. **Manter a evidência de C6 como ponto de partida:** o trace7 já mostra que `initialized.wait()` retornou sem sinal. A próxima run precisa de `[thrw] handoff wait false` com errno para identificar a causa.
3. **Reauditar** após a correção (escopo: QA-6L-01 a 06 e build). Reexecutar a verificação de `nm` por objeto e o build, que não foram possíveis nesta sessão.
4. Ambiente: o shell do QA ficou indisponível (`pwsh.exe: Acesso negado`). Antes da reauditoria, restaurar o acesso ao WSL/pwsh para permitir build e `nm`.

---

### 8. Status final

**FAIL**

Justificativa: o item C6a não cumpre o que afirma (spin não visível em todos os caminhos, sem limite) e o item C6c tem caminho de destroy que quebra o detector (QA-6L-02, MEDIUM, com contrato violado). O build (item 8) não pôde ser verificado nesta sessão (BLOCKED parcial), o que sozinho também impediria PASS.

**Recomendação objetiva: DEVOLVER ao DEV. Não seguir para instalação+execução no console.** Os ajustes são pequenos (limite de spin com abort, release/destroy, censo, sanidade do semáforo, rebuild). Após eles, reauditar; a evidência de hardware de C6 já existe e justifica o trabalho.
