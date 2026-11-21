# Fase 5.3 — GNM Availability Smoke Test

## Status

O aplicativo independente foi compilado, convertido para SELF e empacotado.
Os artefatos passaram pelas inspeções e validações estruturais no host.
Nenhum PKG foi instalado ou executado no PS4; a disponibilidade do módulo e
o resultado da API no firmware 13.50 continuam sem validação física.

## 1. Objetivo e escopo

O teste verifica a presença de `GnmDriver` na lista de módulos carregados e,
somente se a enumeração for completa e o módulo for encontrado, chama uma vez
`sceGnmAreSubmitsAllowed()`. Depois, mantém o processo residente com
`sceKernelUsleep`.

Não há inicialização GNM, submissão, command buffer, PM4, EOP, render target,
shader, VideoOut ou RT64. A chamada e o loop estão em
[gnm_availability_smoke.cpp](../ps4_test/src/gnm_availability_smoke.cpp#L28-L103).

## 2. Estratégia de carregamento do módulo

- A instalação OpenOrbis v0.5.4 não contém um PRX GNM identificado pelo nome.
  O arquivo local `lib/libSceGnmDriver.so` é um stub de linkedição, não um
  PRX distribuível: exporta `sceGnmAreSubmitsAllowed`, não declara
  dependências dinâmicas e seu corpo termina em um salto para si próprio.
  SHA-256 do stub: `21d38ac5e7d79ddc9ee9bc7b9a84547f43ea3144883f6ac787d16704c1b5121f`.
- O ELF linkado declara `libSceGnmDriver.so`; `create-fself` converte essa
  dependência para `libSceGnmDriver.prx` no OELF. Esse PRX não é incluído no
  PKG: a estratégia depende do módulo fornecido pelo firmware.
- O runbook público do OpenGNM declara que seus imports Orbis de
  `libSceGnmDriver` devem ser resolvidos pelo firmware e usa pacotes de
  hardware sem empacotar esse driver. O mesmo documento relata resultados
  físicos, mas não identifica o firmware testado; é uma referência
  secundária, não comprovação para o firmware 13.50:
  [PS4_PACKAGING.md — OpenGNM, commit 4b295ca](https://github.com/PS4-OpenGNM/opengnm/blob/4b295ca54c82c83acf308d1c646a2dfa9ae57350/PS4_PACKAGING.md).
- No aplicativo, `sceKernelGetModuleList` e `sceKernelGetModuleInfo` são
  usados conforme os protótipos locais de `libkernel.h`. O código procura
  `GnmDriver` no nome do módulo e não chama a API GNM caso a enumeração falhe,
  esteja incompleta ou não encontre o módulo. Os nomes e assinaturas estão
  declarados no header local; a semântica de retorno não é documentada ali.
- Como `libSceGnmDriver.prx` é uma dependência obrigatória do OELF, se o loader
  do firmware não resolver o import, o aplicativo pode falhar antes de entrar
  em `main()` e, portanto, antes de produzir seus próprios logs.

## 3. API e tratamento de resultados

O header local `include/orbis/GnmDriver.h` declara:

```c
int32_t sceGnmAreSubmitsAllowed(void);
```

O comentário local documenta `1` como “não vai bloquear
`sceGnmSubmitDone()`” e `0` como “pode bloquear”. O aplicativo registra o
resultado bruto e classifica esses dois valores; qualquer outro valor é
registrado como fora do domínio documentado. Não chama
`sceGnmSubmitDone()` nem outra função GNM.

O header não informa se essa consulta exige inicialização anterior. Não foi
adicionada inicialização presumida; a ausência de pré-condição documentada
permanece uma limitação a considerar antes do teste físico. A chamada não foi
executada no host.

## 4. Implementação e build opt-in

- A enumeração é limitada a 128 módulos. Erros de listagem, inspeção parcial
  ou truncamento causam o skip da consulta e são registrados.
- `main()` chama a consulta no máximo uma vez, condicionada à confirmação do
  módulo, e então chama uma função `[[noreturn]]` que dorme por um segundo e
  repete. O assembly compilado confirma a chamada repetida a
  `sceKernelUsleep` e a ausência de retorno normal do loop.
- O target `ps4_test_gnm_availability` está marcado `EXCLUDE_FROM_ALL`, e
  `ps4_test_gnm_availability_self` é um target separado:
  [CMakeLists.txt](../ps4_test/CMakeLists.txt#L50-L51),
  [configuração de link](../ps4_test/CMakeLists.txt#L97-L102) e
  [geração do SELF](../ps4_test/CMakeLists.txt#L196-L214).
- O `package.sh` existente não foi alterado. Como ele fixa a identidade
  HelloWorld, o PKG experimental foi criado diretamente no diretório de build
  novo, sem sobrescrever pacotes anteriores.

Comandos de configuração e build:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-gnm-availability-20261121/build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4 \
  -DCMAKE_CXX_STANDARD=20

cmake --build /tmp/ps4-gnm-availability-20261121/build \
  --target ps4_test_gnm_availability_self
```

Resultado: sucesso com OpenOrbis v0.5.4, Clang/Clang++ 18.1.3, CMake 3.28.3,
Ninja 1.11.1, target `x86_64-pc-freebsd12-elf` e C++20. A linkedição usou
`ld.lld-18`, `link.x`, PIE, `crt1.o` e `c`, `kernel`, `c++` e `SceGnmDriver`.

## 5. ELF, OELF e SELF

| Inspeção | Resultado |
|---|---|
| ELF | ELF64 PIE, x86-64 |
| OELF | ELF64 x86-64, OSABI FreeBSD |
| `DT_SCE_FILENAME` | `ps4_test_gnm_availability.elf` (nome relativo, sem caminho de host) |
| `DT_NEEDED` no OELF | `libkernel.prx`, `libSceGnmDriver.prx` |
| Import GNM | Somente `sceGnmAreSubmitsAllowed` |
| Imports proibidos | Nenhum import de submit/draw/dispatch GNM, VideoOut ou RT64 |
| SELF | Gerado por `create-fself`; magic `4f 15 3d 1d` |

A inspeção de símbolos indefinidos confirmou que não há import de
`sceGnmSubmit*`, draws, dispatches ou APIs de apresentação. A desassembly de
`main()` mostra um único ponto de chamada para `sceGnmAreSubmitsAllowed`,
protegido pela verificação de módulo; o loop residente não retorna.

## 6. PKG e conteúdo

PKG:

`/tmp/ps4-gnm-availability-20261121/build/pkg-output/IV0000-GNM000001_00-AVAILSMOKE000000.pkg`

Metadados:

- `TITLE_ID=GNM000001` (identidade experimental, diferente de `BREW00083`);
- `CONTENT_ID=IV0000-GNM000001_00-AVAILSMOKE000000`;
- `TITLE=GNM Availability Smoke Test`;
- `VERSION=1.00`.

O pacote contém `eboot.bin`, `sce_module/libc.prx`,
`sce_module/libSceFios2.prx`, `param.sfo` e `icon0.png`. O PkgTool também
gera `sce_sys/keystone`. Não há PRX GNM no pacote, nem ROM, BIOS ou recurso
comercial.

`PkgTool.Core pkg_validate --verbose` concluiu com sucesso para limites,
digests, hashes e assinaturas debug. A extração do PKG confirmou os arquivos
de `uroot`; `eboot.bin` e os dois PRXs foram comparados byte a byte com o
staging. Os PRXs do staging também correspondem byte a byte às cópias do
sample HelloWorld da toolchain. `icon0.png` extraído corresponde byte a byte
ao staging. Os campos do SFO extraído correspondem aos do staging; a
comparação semântica excluiu apenas `PUBTOOLINFO` e `PUBTOOLVER`, que o
PkgTool adiciona durante a geração do pacote.

## 7. SHA-256

| Artefato | SHA-256 |
|---|---|
| Fonte `gnm_availability_smoke.cpp` | `2ea51f044539b0eab4c4cf4f131d70f716f6890a30ecf7ba619545004a952284` |
| ELF | `d68421cb7848eabbcea1d8c80bad829333e5227e56a2db2f17c09df8411df9cb` |
| OELF | `7309d3b7dadbbc75046e66cf2859d0fd619313932a7c9190e1a8bb379bf3f181` |
| SELF `eboot.bin` | `c6823691ae3852b38671be2bb33a178145d08d0efb13d29a3ef95441d4c9357d` |
| PKG | `5b32775c68c1324d976f34ba82f8cb7ba8bf226f609b8e380a363d0cc6ba402e` |
| `libc.prx` | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `libSceFios2.prx` | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |
| `param.sfo` do staging | `991c621cf681e467969cd908e5de9561683bec2d5f3e23e39ef2971c7f808c85` |
| `icon0.png` | `96d5f54c31b071a72bba1f05fcbf70c23df2a2c6b9edb2a25d8f44f05f827e63` |

## 8. Limitações e próximo passo

- A presença, resolução e compatibilidade de `libSceGnmDriver.prx` no PS4
  com firmware 13.50 não foram verificadas.
- A documentação local não define pré-condição de inicialização para
  `sceGnmAreSubmitsAllowed`; o host não pode validar seu comportamento em
  hardware.
- O Title ID experimental não foi consultado contra os títulos já instalados
  no console; confirme que não há colisão antes de instalar.
- Nenhum pacote foi instalado ou executado. O próximo passo é revisar este
  relatório e autorizar separadamente o teste físico. Não avançar para
  submissão GNM/Smoke Test 2.
