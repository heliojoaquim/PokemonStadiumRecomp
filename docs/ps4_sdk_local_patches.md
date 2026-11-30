# Divergências locais do bundle Orbis-SDK (`/home/helio_coelho/stadiumPS4/orbis-sdk-v1`)

O bundle (`sdk/` + `orbis-compat/` + `mesa/`) **não é um repositório git** — é uma
árvore instalada fora do controle de versão. Toda alteração feita nele pelo port
fica registrada aqui, com o motivo, a evidência e o que quebra se for perdida
(uma reinstalação do bundle apaga tudo isto).

Regra: **nunca** alterar o bundle sem acrescentar uma entrada nesta página.
Nenhum NID, símbolo ou layout de estrutura é inventado: quando um valor vem do
Conker-PS4 (mesma pilha N64ModernRuntime + RT64 + RADV), ele está marcado como tal.

---

## 1. `orbis-compat/scripts/ps4/make-pkg.sh` — `ATTRIBUTE` do param.sfo

| | |
|---|---|
| arquivo | `orbis-compat/scripts/ps4/make-pkg.sh` (bloco `sfo_set`, ~linha 283) |
| antes | `sfo_set ATTRIBUTE Integer 4 0` |
| depois | `sfo_set ATTRIBUTE Integer 4 65536`  (= `0x00010000`) |
| data | 2026-11-30 (boot test #7) |

**Por quê.** `ATTRIBUTE=0` faz o kernel entregar o app com **6 núcleos**. O trace
de boot #7 (`/data/psr_boot_trace.log`) mediu `creator_affinity=0x3F` e toda
chamada `scePthreadSetaffinity(pthread_self(), 0x7F)` voltou `0x80020001`
(EINVAL): o bit `0x40` (core 6) **não existe** para o processo, e reaplicar
`0x7F` nunca poderia funcionar. O Conker-PS4 — mesma pilha, jogável no console —
usa `ATTRIBUTE=0x20814016`, que contém o bit `0x00010000` = "7 núcleos".

**O que foi adotado e o que NÃO foi.** Só o bit `0x00010000`. O resto do valor do
Conker (`0x20814016`) **não** foi copiado, e `CATEGORY` continua `gd`: o `gde`
do Conker é exigência do Piglet, e este build usa RADV + `libSceVideoOut`
direto — trocar a categoria mudaria o runtime gráfico, não a afinidade.

**Decimal, não hexadecimal.** O parser de `--value` do `PkgTool.Core` (binário
.NET de 78 MB) não é documentado e não pode ser exercitado fora do wrapper do
`make-pkg.sh` (falha no `AppDomain.get_FriendlyName()` ao rodar solto em /tmp).
`65536` é o mesmo inteiro de `0x00010000` e não tem como ser mal interpretado;
um `0x...` recusado pelo parser derrubaria o empacotamento (ou, pior, viraria 0).

**Como verificar depois de instalar.** No trace, a primeira linha
`[thrw] first create: creator_affinity=0x...` deve mostrar `0x7F` (não `0x3F`) e
não deve haver nenhuma linha `[thrw] setaffinity(0x7F) failed`.

**Se o bundle for reinstalado**, esta linha volta a `0` e o sintoma reaparece como
`EINVAL` em toda thread, com o jogo ainda rodando em 6 núcleos.

---

## Modelo para novas entradas

```
## N. <caminho relativo ao bundle> — <o que mudou em uma linha>
| antes | ... |
| depois | ... |
| data | ... |
Por quê: <evidência medida, número de trace, ou "padrão do Conker-PS4">.
O que NÃO foi adotado: <...>
Como verificar: <linha de trace / teste>.
```
