# Fase 5.3 — Correção do diagnóstico GNM

## Resultado

A saída de diagnóstico foi corrigida: cada mensagem é agora formatada com
newline e enviada diretamente a `sceKernelDebugOutText`. O target isolado foi
recompilado, convertido para SELF e empacotado com a identidade já corrigida.
O PKG passou pela validação estrutural e foi extraído para comparação com o
staging.

**Build e empacotamento: aprovados. Teste físico do novo PKG: pendente.**
Nenhum pacote foi instalado ou executado no PS4 nesta etapa. Não iniciar a
Etapa 5.4 antes da revisão do resultado físico desta etapa.

## 1. Alteração de diagnóstico e API

A única alteração de código desta etapa foi em
[`log_message()`](../ps4_test/src/gnm_availability_smoke.cpp#L12). A função
continua enviando a mensagem ao `stdout` e agora usa `snprintf` para criar uma
string terminada em newline, que é passada diretamente a
`sceKernelDebugOutText(0, debug_message)`. O retorno da escrita de diagnóstico
é verificado e, em caso de falha, o erro é impresso em `stdout`.

A checagem de módulos não foi alterada. O app só prossegue quando a listagem
e a inspeção estão completas e um nome contendo `GnmDriver` é encontrado
([`find_gnm_driver_module()`](../ps4_test/src/gnm_availability_smoke.cpp#L36)).
Nesse caso, em [`main()`](../ps4_test/src/gnm_availability_smoke.cpp#L91), o
app registra o início da consulta, chama `sceGnmAreSubmitsAllowed()` uma vez,
registra o valor bruto e classifica `0`, `1` ou qualquer outro valor. Não foi
adicionada inicialização GNM nem outra chamada funcional.

O header local declara `int32_t sceGnmAreSubmitsAllowed(void)` e documenta os
significados de `0` e `1`, mas não especifica pré-condições de inicialização.
No teste físico anterior, o log continha oito mensagens `%s`, número que
corresponde ao caminho em que o módulo é encontrado, a chamada retorna e o
app entra no loop residente. Isso é evidência empírica de que a chamada
anterior retornou, mas não confirma seu valor nem prova comportamento em
outros firmwares. A consulta foi mantida sem inventar uma inicialização.

## 2. Build e conversão para SELF

Diretório isolado:

`/tmp/ps4-gnm-availability-diagnostic-20261121/build/`

Configuração e build:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-gnm-availability-diagnostic-20261121/build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4 \
  -DCMAKE_CXX_STANDARD=20

cmake --build /tmp/ps4-gnm-availability-diagnostic-20261121/build \
  --target ps4_test_gnm_availability_self
```

O target de aplicação continua `EXCLUDE_FROM_ALL`
([`CMakeLists.txt`](../ps4_test/CMakeLists.txt#L50-L51)); foi solicitado
explicitamente apenas o target `ps4_test_gnm_availability_self`
([configuração SELF](../ps4_test/CMakeLists.txt#L196-L214)). Resultado:

- OpenOrbis Toolchain v0.5.4; Clang/Clang++ 18.1.3.
- Target `x86_64-pc-freebsd12-elf`; C++20.
- ELF, OELF e SELF gerados com sucesso.
- `DT_SCE_FILENAME` permanece relativo.
- OELF declara `libkernel.prx` e `libSceGnmDriver.prx`.
- O único import GNM é `sceGnmAreSubmitsAllowed`.
- Não foram encontrados imports de submit/draw/dispatch GNM, VideoOut ou
  RT64.
- O SELF tem magic `4f 15 3d 1d`.

O primeiro empacotamento não iniciou porque o runtime .NET não aceitou a
versão do PkgTool com a configuração inicial. Foi repetido com
`DOTNET_ROLL_FORWARD=Major` definido antes de iniciar o PkgTool, e concluiu
com sucesso. Nenhum pacote anterior foi sobrescrito.

## 3. PKG, identidade e validação

O novo PKG foi produzido usando o SELF recém-gerado e staging isolado, sem
usar o `package.sh` existente, que fixa a identidade HelloWorld.

- `TITLE_ID=GNMA00001`
- `CONTENT_ID=IV0000-GNMA00001_00-AVAILSMOKE000000`
- `TITLE=GNM Availability Smoke Test`
- `VERSION=1.00`

O `content_id` do GP4, o `CONTENT_ID` do SFO extraído e o nome do PKG
correspondem. `pkg_validate --verbose` passou. A extração do pacote foi
concluída. Foram confirmados:

- `eboot.bin` extraído idêntico ao SELF no staging.
- `libc.prx` e `libSceFios2.prx` extraídos idênticos ao staging.
- `icon0.png` extraído idêntico ao staging.
- Campos do SFO extraído idênticos aos do staging, exceto os campos
  `PUBTOOLINFO` e `PUBTOOLVER` adicionados pelo PkgTool.
- `TITLE_ID`, `CONTENT_ID`, título e versão presentes com os valores acima.
- PKG copiado para a pasta `output/` com hash idêntico ao PKG validado.

Os PRXs não foram alterados. Não há PRX GNM no pacote; a resolução de
`libSceGnmDriver.prx` depende do firmware, conforme a estratégia já
documentada em
[`PS4_GNM_AVAILABILITY_SMOKE_REPORT.md`](./PS4_GNM_AVAILABILITY_SMOKE_REPORT.md).

## 4. SHA-256

| Artefato | Caminho | SHA-256 |
|---|---|---|
| Fonte | `ps4_test/src/gnm_availability_smoke.cpp` | `ebb96ab3960fdfda8ab5ce39dcd429c4872c2a223a672720d8ee0d90697681e5` |
| ELF | `/tmp/ps4-gnm-availability-diagnostic-20261121/build/ps4_test_gnm_availability.elf` | `3dcb12f004bc73b00becd08c8408f9bfd23103c9a61a7022e067757278d310a4` |
| OELF | `/tmp/ps4-gnm-availability-diagnostic-20261121/build/ps4_test_gnm_availability.oelf` | `60b467a332753d3d93c128b8307ac28c39bdca3dd5eb15774c8a8269012e6aca` |
| SELF | `/tmp/ps4-gnm-availability-diagnostic-20261121/build/eboot_ps4_test_gnm_availability.bin` | `bfcd6a1895f729a2028220af099fc882af80365a9fc0c0db4ae7dcefdf429b96` |
| PKG | `/tmp/ps4-gnm-availability-diagnostic-20261121/pkg-output/IV0000-GNMA00001_00-AVAILSMOKE000000.pkg` | `f3c27d69c6c93d6ebdd312c9fd0dad069aaecc075015324fc83c99e641e00de1` |
| Cópia para transferência | `output/GNMAvailabilitySmoke_GNMA00001_Diagnostic.pkg` | `f3c27d69c6c93d6ebdd312c9fd0dad069aaecc075015324fc83c99e641e00de1` |
| `libc.prx` | staging | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `libSceFios2.prx` | staging | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |

O PKG tem 6.619.136 bytes.

## 5. Arquivos e próximo passo

- Alterado: `ps4_test/src/gnm_availability_smoke.cpp` — somente saída de
  diagnóstico.
- Criado: este relatório.
- Criado: `output/GNMAvailabilitySmoke_GNMA00001_Diagnostic.pkg`.
- Não alterados nesta etapa: CMake, `package.sh`, PRXs, runtime principal,
  dependências e demais funcionalidades.

Instale e execute somente o PKG com sufixo `_Diagnostic` no teste físico.
Verifique se as mensagens do módulo e o retorno bruto de
`sceGnmAreSubmitsAllowed()` aparecem legivelmente. A instalação e a execução
do novo pacote, o valor observado e a estabilidade do loop permanecem
pendentes de confirmação no console. Não avançar para command buffers antes
de registrar esse resultado.
