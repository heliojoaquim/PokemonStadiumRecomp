# Build VideoOut CPU Smoke Test após correção B1

Data: 2026-11-21  
Toolchain: OpenOrbis PS4 Toolchain v0.5.4  
Build isolado: `/tmp/ps4-videoout-smoke-b1-20261121/build/`

## 1. Correção B1 na fonte

Antes do build, foi confirmado que `OrbisVideoOutBufferAttribute` é membro de
`VideoOutState` e que o tipo não pode ser copiado nem movido. O estado é
criado em `main()` e passado por referência; `initialize()` e `cleanup()`
usam esse mesmo objeto. Tanto `sceVideoOutSetBufferAttribute` quanto
`sceVideoOutRegisterBuffers` recebem `&state.buffer_attribute`.

O ELF compilado também foi inspecionado: a desassembly mostra a mesma
derivação do ponteiro do estado (`state + 0x38`) nas chamadas de configuração
e registro do atributo. Isso confirma que o código compilado inclui a
correção B1.

Fonte compilada:
[videoout_smoke.cpp](../ps4_test/src/videoout_smoke.cpp)

## 2. Verificação antes do build

- O diretório `/tmp/ps4-videoout-smoke-b1-20261121/build/` não existia antes
  da configuração.
- O target continua opt-in: `ps4_test_videoout_smoke` está marcado
  `EXCLUDE_FROM_ALL`, e `ps4_test_videoout_smoke_self` é um target separado
  em [CMakeLists.txt](../ps4_test/CMakeLists.txt).
- A configuração define C++20 e `x86_64-pc-freebsd12-elf`.
- Clang e Clang++ 18.1.3, CMake 3.28.3 e Ninja 1.11.1 foram encontrados no
  ambiente. O SDK usado foi o instalado em
  `/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4`.
- O SHA-256 do `CMakeLists.txt` coincide com o registrado no relatório
  anterior. Não foram editados CMake, `package.sh`, fontes ou outros arquivos
  do port nesta tarefa; os artefatos gerados ficaram no diretório novo.

## 3. Configuração e build

Comandos executados:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-videoout-smoke-b1-20261121/build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4

cmake --build /tmp/ps4-videoout-smoke-b1-20261121/build \
  --target ps4_test_videoout_smoke_self --verbose
```

Resultado: configuração concluída e build do target solicitado concluído com
sucesso. O comando de compilação usou
`--target=x86_64-pc-freebsd12-elf` e `-std=c++20`; a linkedição usou
`ld.lld-18`, o script `link.x` da OpenOrbis e as bibliotecas `c`, `kernel`,
`c++` e `SceVideoOut`. O target executado gerou o ELF, OELF e SELF sem
compilar ou gerar o PKG anterior.

## 4. ELF, OELF, SELF e imports

| Artefato | Resultado da inspeção |
|---|---|
| ELF `ps4_test_videoout_smoke.elf` | ELF64 little-endian, x86-64, PIE |
| OELF `ps4_test_videoout_smoke.oelf` | ELF64 x86-64, OSABI FreeBSD, tipo Orbis `0xfe10` |
| `DT_SCE_FILENAME` | `ps4_test_videoout_smoke.elf`; nome relativo, sem caminho de host |
| SELF `eboot_ps4_test_videoout_smoke.bin` | Criado por `create-fself`; magic em bytes `4f 15 3d 1d` (`0x1d3d154f`) |
| Dependências dinâmicas | `libkernel.so` e `libSceVideoOut.so`; no OELF, `libkernel.prx` e `libSceVideoOut.prx` |
| GNM / RT64 | Nenhum nome de dependência ou símbolo importado encontrado |

A tabela de símbolos indefinidos contém as APIs de kernel e VideoOut usadas,
além de símbolos C/POSIX. Não há imports GNM. A desassembly dos dois pontos de
uso do atributo mostrou `state + 0x38` como endereço recebido por
`sceVideoOutSetBufferAttribute` e `sceVideoOutRegisterBuffers`.

Inspeções realizadas incluíram `file`, `readoelf --dynamic`,
`readelf -d`, `llvm-readelf-18 -h`, `llvm-nm-18 -D --undefined-only`,
`llvm-objdump-18 --disassemble --demangle` e leitura do magic do SELF.

## 5. Empacotamento e validação

O PKG foi criado com o `package.sh` existente, sem modificá-lo, usando
`PkgTool.Core.dll` e .NET SDK 8.0.134:

```sh
TOOL=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4
OO_PKGTOOL_DLL="$TOOL/bin/windows/PkgTool.Core.dll" \
DOTNET_ROLL_FORWARD=Major \
bash /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/package.sh \
  "$TOOL" /tmp/ps4-videoout-smoke-b1-20261121/build \
  /tmp/ps4-videoout-smoke-b1-20261121/build/eboot_ps4_test_videoout_smoke.bin
```

`pkg_validate --verbose` concluiu com `[OK]` nos limites, digests, hashes e
assinaturas debug. A listagem e extração do PKG concluíram. O pacote contém o
SELF como `eboot.bin`, os dois PRXs em `sce_module/`, `PARAM_SFO` e
`ICON0_PNG`.

Verificações de conteúdo:

- `TITLE_ID=BREW00083`;
- `CONTENT_ID=IV0000-BREW00083_00-HELLOWORLD000000`;
- `sce_module/libc.prx` e `sce_module/libSceFios2.prx` correspondem byte a
  byte à origem do sample HelloWorld e aos arquivos extraídos do novo PKG;
- `param.sfo` e `icon0.png` do novo staging correspondem byte a byte aos do
  staging do pacote VideoOut anterior; o relatório de implementação anterior
  registrou esses arquivos como byte a byte iguais aos do build HelloWorld;
- o script compara os campos do SFO staging com os extraídos e compara o
  ícone extraído com o staging; ambos passaram;
- `eboot.bin` staging e extraído correspondem byte a byte.

Metadados listados pelo PkgTool:

```text
TITLE_ID=BREW00083
CONTENT_ID=IV0000-BREW00083_00-HELLOWORLD000000
TITLE=OpenOrbis Toolchain Test
VERSION=1.00
```

## 6. SHA-256 e caminho do PKG

| Artefato | SHA-256 |
|---|---|
| Fonte `videoout_smoke.cpp` | `12ae85c1fa8eea2461ec17be6a0f933716bba368ff6a39b368fbadc6983392fe` |
| ELF | `4f9ceee6ed9cc9dede82508f24edb1685e6eec3ff4429e06f9cecb194660b75a` |
| OELF | `a8142a2b78dd2d487fbb2842598cf4c9ab8045830005904b8da9d5d0c63dd49e` |
| SELF `eboot.bin` | `040a92e1212e501b5093e5fb1a1a463e11c3addcfecc126eb0f9f3bf074043e1` |
| PKG | `49933725efe3297f5ad40c4e20a05919f208ab5a178e6186511bea429a428201` |

Caminho absoluto do novo PKG:

`/tmp/ps4-videoout-smoke-b1-20261121/build/pkg-output/IV0000-BREW00083_00-HELLOWORLD000000.pkg`

## 7. Limitações e execução no console

O build, a criação de SELF e a validação estrutural do PKG foram realizados
no host. Nenhum pacote foi instalado ou executado no PS4; portanto, esta
validação não comprova funcionamento de VideoOut ou apresentação de imagem
no hardware. R1–R4 do relatório de revisão permanecem abertos.
