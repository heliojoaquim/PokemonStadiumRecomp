## QA REPORT

### 1. Identificação
- Tarefa: Auditoria do dynjit (JIT de código copiado para RDRAM, janela dinâmica), commit runtime `6e57ce6` sobre `ba1a8c7`/`71f475b`; principal `47eb9f4` (banner NEW RUN).
- Componente: `lib/N64ModernRuntime/librecomp/src/overlays.cpp` (submódulo), com dependências em `N64Recomp/src/analysis.cpp` e `N64Recomp/LiveRecomp/live_generator.cpp`.
- Escopo: itens 1–5 da solicitação. Item 6 (build) não repetido, conforme pedido.
- Data da auditoria: 30/11/2026.
- Restrição: somente leitura. Nenhum código de produção alterado, nada executado no console, nenhum `find /`.

### 2. Resumo executivo
A extensão do JIT para a janela dinâmica foi auditada por leitura de código. Não houve execução de testes; nenhum resultado de teste está sendo afirmado aqui.

Pontos que reprovam a instalação:
- No console (`__ORBIS__`), o JIT não tem watchdog nem SEH. O comentário do DEV afirma que os "mesmos guards" valem, mas o ramo não-Windows de `jit_compile_function` é só `std::thread` + `join()` (overlays.cpp ~3992–4001), e `jit_compile_seh` não tem `try` fora de `_WIN32` (~3904–3907). Um codegen que trave ou falhe trava ou derruba o jogo, e agora esse caminho fica acessível a bytes que o jogo controla.
- Não existe invalidação do código compilado. Uma vez registrado em `func_map`, o nativo fica para sempre, mesmo que o jogo sobrescreva aqueles bytes depois. Nenhum caminho remove entradas de `func_map` para essa janela (única remoção é o teste `evict_all`, ~6159).
- A validação de limites (`discover_function_bounds`) não rejeita dados: é uma varredura linear sem `isValid()`, e a única rejeição é `analyze_instruction` (analysis.cpp 424–652, em especial 503). Dados com zeros (`nop`) não são terminais e a varredura vai até o fim da janela de 32 KiB.
- O commit `6e57ce6` inclui também `ultramodern/src/platform/ps4/audio.cpp` (+270/−137), vindo de `71f475b`. Isso está fora do escopo declarado pelo DEV ("overlays.cpp +121/−11") e não foi auditado.

O latch do dump (item 3) e o isolamento para desktop (item 5) estão corretos. A recursão de compilação (1c) não existe em tempo de compilação. A janela (item 2) tem um problema de documentação e de código morto.

### 3. Arquivos analisados
- `lib/N64ModernRuntime/librecomp/src/overlays.cpp`: diff completo `ba1a8c7..6e57ce6` (linhas ~4052–4146 dump e dynjit; ~4155–4215 trampolim `__ORBIS__`; ~4293–4353 elegibilidade e JIT; ~3783–3880 `jit_compile_inner`; ~3889–4006 SEH/watchdog; ~4028–4040 `jit_tier_enabled`; ~4436–4481 caminho de fragmento, somente para entender o clamp `RDRAM_END`; ~6152–6169 `evict_all`).
- `lib/N64ModernRuntime/N64Recomp/src/analysis.cpp`: `discover_function_bounds` (424–652).
- `lib/N64ModernRuntime/N64Recomp/LiveRecomp/live_generator.cpp` (1372–1391): `get_function` emitido via `sljit_emit_icall` (chamada em execução, não em compilação).
- `lib/N64ModernRuntime/N64Recomp/include/recompiler/live_recompiler.h` (69–87): assinatura de `LiveGeneratorInputs`.
- `lib/N64ModernRuntime/librecomp/src/recomp.cpp` (1228–1241): mapa de memória do guest (OSIoMesg 0x80800000, patch 0x80801000, heap O1 0x81000000+).
- `ps4_game/ps4_thread_wrap.cpp` (103) e busca global por `setenv|putenv|getenv` em `ps4_game/`: verificação de como `PSR_*` chega ao console.
- `lib/N64ModernRuntime/N64Recomp/src/main.cpp` (890–912) e `recomp.cpp` (~1275–1299): verificação de tratamento de `isValid` no recompilador (parcial, ver ressalvas).

### 4. Testes executados
Nenhum teste dinâmico foi executado. Os itens abaixo são inspeção estática.

| Teste | Objetivo | Procedimento | Resultado | Evidência |
|---|---|---|---|---|
| T-1a Bounds aceita dados | Verificar se `discover_function_bounds` rejeita dados | Leitura do BFS/varredura linear | **Reprovado** (inspeção): a varredura não valida `isValid()`; só `analyze_instruction` rejeita | analysis.cpp 459–642, 503 |
| T-1a' Codegen para palavra inválida | Confirmar que o codegen falha limpo | Leitura de `handled=false` / `isValid` | **Inconclusivo**: não rastreei o LiveGenerator até o fim para palavras inválidas | recomp.cpp ~1275–1299 |
| T-1a'' Hang/crash no console | Verificar guarda no `__ORBIS__` | Leitura de `jit_compile_function` e `jit_compile_seh` | **Reprovado** (inspeção): sem watchdog, sem SEH fora de `_WIN32` | overlays.cpp 3904–3907, 3992–4001 |
| T-1b Cache de falha | Dados não são re-tentados a cada chamada | Leitura de `dyn_jit_already_failed` / `mark_failed` | **Aprovado com ressalva**: cache de 32 slots, round-robin, sem deduplicação; após 32 falhas distintas, endereços antigos voltam a tentar JIT | overlays.cpp ~4124–4146, 4349 |
| T-1c Recursão | Compilação não recursiva; bounded | Leitura de `get_function` no codegen | **Aprovado**: `get_function` é chamado em execução (sljit_emit_icall), não em compilação; cada endereço compila no máximo uma vez com sucesso | live_generator.cpp 1372–1391 |
| T-1c' Invalidação | Código compilado acompanha mudanças da RDRAM | Busca por remoção de `func_map` | **Reprovado**: não existe invalidação | overlays.cpp 296, 6159 (só evict-test) |
| T-2 Janela | Validar limites da janela | Leitura de `addr_in_dynamic_code_window` e `jit_compile_inner` | **Parcial**: a parte ≥0x80800000 é inalcançável (rejeitada em 3783); a janela efetiva é [0x80400000, 0x80800000) | overlays.cpp 4119–4122, 3783–3787 |
| T-3 Dump 1× por endereço | Latch independente do contador | Leitura de `dump_first_hit` e `g_dump_entered` | **Aprovado com ressalva**: não dispara em loop; mas a tabela de 16 slots é round-robin, então um endereço pode re-disparar após 16 outros misses distintos | overlays.cpp ~4055–4071, 4182, 4195 |
| T-4 `PSR_DYN_JIT=0` | Escotilha desliga a extensão | Leitura de `dyn_jit_enabled` e ramo de elegibilidade | **Aprovado no código**; **não operável no console**: a variável não é definida em lugar nenhum do repositório | overlays.cpp ~4106–4117; busca em `ps4_game/` sem `setenv` |
| T-5 Isolamento desktop | Nada do dynjit compila fora de `__ORBIS__` | Leitura dos blocos `#if` 4042–4146, 4155–4215, 4293–4353 | **Aprovado**: todo código novo está dentro de `#if defined(__ORBIS__)`, sem blocos aninhados que escapem | overlays.cpp 4042, 4146, 4293–4314, 4612 |

### 5. Problemas encontrados

**DYN-01 — Sem watchdog nem SEH no console para o JIT dinâmico**
- Severidade: **HIGH**
- Arquivo/linha: overlays.cpp 3904–3907 (SEH só em `_WIN32`), 3992–4001 (ramo não-Windows: `std::thread` + `join()` sem limite de tempo), 4293–4314 (elegibilidade habilitada também em `__ORBIS__`).
- Reprodução: no console, um endereço na janela cujo conteúdo leve o sljit a travar ou falhar. Não reproduzido: nenhum teste foi rodado.
- Esperado (conforme comentário do DEV): "mesmos guards (jit tier + SEH worker + discover_function_bounds)" com watchdog de 2 s.
- Observado: no `__ORBIS__` não há watchdog nem SEH. Um hang trava a thread do jogo e uma falha derruba o processo.
- Nota: o caminho de compilação já existia para gaps estáticos. O que é novo é a superfície: bytes que o jogo escreve passam a ser compilados.

**DYN-02 — Não há invalidação de código compilado**
- Severidade: **HIGH**
- Arquivo/linha: overlays.cpp 3873–3877 (registro em `func_map`), sem remoção correspondente para a janela. Única remoção: 6159 (teste `evict_all`).
- Reprodução: o jogo copia código X para 0x804FF060, chama (JIT registra), depois copia código Y no mesmo endereço e chama de novo. Esperado: executar Y. Observado: executa o X compilado (inferido da leitura; não reproduzido).
- Impacto: execução de código obsoleto em silêncio, sem crash, difícil de diagnosticar.

**DYN-03 — Validação de limites não rejeita dados**
- Severidade: **MEDIUM** (sobe para HIGH se DYN-01 não for resolvido)
- Arquivo/linha: analysis.cpp 459–642 (varredura linear), 503 (única rejeição, via `analyze_instruction`), 640 (avanço sem validação).
- Impacto: dados com zeros ou palavras decodificáveis viram "funções" de até 32 KiB. A compilação só ocorre se algo chamar esse endereço, então o efeito é semelhante ao que o interp faz hoje, mas com código nativo produzido de dados. Não é uma nova exposição de segurança de escrita: o guest já pode executar a própria RDRAM pelo interp.
- Ressalva: não confirmei até o fim o comportamento do LiveGenerator para palavras inválidas (ver T-1a').

**DYN-04 — Janela declarada não corresponde ao alcance efetivo**
- Severidade: **MEDIUM** (documentação e raciocínio; sem falha observada)
- Arquivo/linha: overlays.cpp 4119–4122 (janela [0x80400000, 0x81200000)) vs 3783–3787 (rejeita `vram >= 0x80800000`).
- Impacto: a metade alta da janela, que inclui OSIoMesg (0x80800000), patch data (0x80801000) e o início do heap O1 (0x81000000), é código morto. O DEV afirmou que a janela termina em 0x81200000 para excluir seções, mas não justifica a região [0x8007ED80, 0x80400000) nem por que o limite inferior é 0x80400000. Falha no interp, não crash, se o jogo colocar código ali.
- Observação: o clamp `RDRAM_END = 0x800000` (3791–3796) subtrai sem sinal para `pbase >= 0x800000`, mas isso é inalcançável por causa de 3783. Com as guardas atuais, é seguro; qualquer mudança futura na guarda de 3783 expõe o underflow (body de ~4 GB).

**DYN-05 — Escotilha `PSR_DYN_JIT=0` não funciona no console**
- Severidade: **MEDIUM** (operacional)
- Arquivo/linha: overlays.cpp ~4106–4117 (`std::getenv`); busca em `ps4_game/` sem `setenv`/configuração (único `getenv` encontrado: `PSR_THREAD_PIN`).
- Impacto: no PS4 a variável é sempre nula, então o JIT dinâmico fica sempre ligado. Não há como desligá-lo sem recompilar. O código do ramo `=0` está correto no desktop, mas no console não é uma escotilha.

**DYN-06 — Cache de falha e dump com tabelas pequenas (round-robin)**
- Severidade: **LOW**
- Arquivo/linha: overlays.cpp ~4124–4146 (32 slots), ~4055–4071 (16 slots, sem deduplicação; check-then-insert não atômico).
- Impacto: após 32 (ou 16) endereços distintos, entradas antigas são sobrescritas: falhas voltam a tentar JIT (sem o watchdog do DYN-01 isso é custo real), e o dump pode repetir. Não é loop infinito, mas pode inflar o log se mais de 16 endereços alternarem.

**DYN-07 — Escopo do commit inclui `audio.cpp` não auditado**
- Severidade: **MEDIUM** (processo)
- Arquivo/linha: `ultramodern/src/platform/ps4/audio.cpp` (+270/−137) dentro de `ba1a8c7..6e57ce6` (vindo de `71f475b`).
- Impacto: se o pacote for instalado a partir de `6e57ce6`, a mudança de áudio vai junto sem avaliação. Pedir ao DEV para separar ou declarar.

**DYN-08 — Dump 1× por endereço (item 3)**
- Severidade: **INFO** (ver DYN-06)
- Resultado: o gatilho não depende do rate-counter (latch separado, `g_dump_entered` para o trampolim, `dump_first_hit` para o dump), o que é correto. O objetivo de "1× por endereço" vale com ressalvas de tabela pequena.

**DYN-09 — Repositório com estado sujo**
- Severidade: **INFO**
- Observação: submódulo `N64Recomp` com modificação (`m N64Recomp` no status do runtime); árvore principal com `m disasm` e vários arquivos não rastreados em `logs/console/`. Não afeta a conclusão, mas o pacote deve ser gerado a partir de árvore limpa.

### 6. Riscos identificados
- **Travamento ou crash do jogo no console** por codegen sem guarda (DYN-01). O risco cresce com a frequência de chamadas a endereços de dados, e agora não há como desligar o JIT no console (DYN-05).
- **Execução de código obsoleto** sem diagnóstico (DYN-02).
- **Comportamento divergente do interp**: código nativo gerado de dados pode produzir efeitos diferentes do interp (que aborta em instruções não suportadas). O resultado do jogo deixa de ser o mesmo do interp floor para essas funções.
- **Log flood** e re-tentativas de JIT por causa das tabelas round-robin (DYN-06).
- **Mudança de áudio não avaliada** entrando junto (DYN-07).
- Risco de segurança: sem escalada identificada. O guest já executa código da própria RDRAM pelo interp; o JIT não ganha acesso a memória fora da RDRAM (acessos seguem o mapeamento de MEM_W, não verificado em detalhe nesta auditoria).

### 7. Recomendações
Ao DEV:
1. Implementar guarda de tempo e de falha no console (ou aceitar explicitamente o risco e documentar). O comentário deve refletir o que o código faz.
2. Adicionar invalidação: por exemplo, guardar hash do conteúdo (como o caminho de fragmento já faz) e revalidar antes de chamar, ou remover de `func_map` quando a RDRAM for sobrescrita nessa janela.
3. Fazer a janela refletir o alcance real: remover a metade ≥0x80800000 ou justificar, e documentar por que 0x80400000 e por que o gap [0x8007ED80, 0x80400000) fica de fora.
4. Tornar `PSR_DYN_JIT` operável no console (constante de build ou arquivo de configuração lido no boot), senão remover a afirmação de "escotilha".
5. Separar o commit de `audio.cpp` ou declará-lo no escopo e auditá-lo.
6. Substituir as tabelas round-robin por entradas com deduplicação, ou documentar o limite.
7. Confirmar, por teste, o comportamento do LiveGenerator para palavras inválidas (T-1a').

Ao CTO:
- Não instalar e rodar no console a partir de `6e57ce6` nesta forma. Um teste de captura controlado só faz sentido se o CTO autorizar explicitamente o risco de DYN-01 e DYN-02, e com o áudio fora do pacote.
- Antes de nova avaliação, rodar testes de regressão no desktop (com `PSR_DYN_JIT=0` e `=1`) e um teste dedicado para dados-como-código e para sobrescrita de código, que não existem hoje.

### 8. Status final
**FAIL**

Motivo: DYN-01 (HIGH, sem guarda no console) e DYN-02 (HIGH, sem invalidação) impedem a aprovação. Não há testes dinâmicos executados; a auditoria é somente estática.

Recomendação de instalação: **DEVOLVER AO DEV**. Não seguir para install+run como está.

Ressalvas de cobertura: nenhum teste dinâmico foi executado (proibido pelo escopo: não executar no console). Os resultados são inspeção de código. O comportamento do LiveGenerator para palavras inválidas (T-1a') permanece inconclusivo.
