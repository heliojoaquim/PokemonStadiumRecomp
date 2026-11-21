# Relatório: VideoOut CPU Smoke Test PS4

Data: 2026-11-21  
Toolchain: OpenOrbis PS4 Toolchain v0.5.4  
Build: `/tmp/ps4-videoout-smoke-20261121/build/`

## 1. Objetivo e escopo

Foi criado um aplicativo PS4 independente para exercitar apenas o caminho:

```a
CPU -> memória direta -> buffers de scanout -> VideoOut -> tela
```

O aplicativo consulta a resolução, preenche dois buffers lineares com azul,
registra-os no VideoOut e alterna os flips sincronizados por event queue.
Depois da apresentação inicial, continua residente e não retorna de `main()`.

Não foram usados GNM, command buffers, render targets, shaders ou RT64. O PKG
foi compilado e validado estruturalmente, mas **não foi instalado nem
executado no PS4**. Portanto, este relatório não afirma que o VideoOut
funcionará no firmware 13.50 nem que a tela exibirá azul no console.

## 2. Sample usado como referência

Referência primária:

`/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/samples/graphics/`

Arquivos lidos integralmente:

- `README.md`, `Makefile` e `graphics/main.cpp`;
- `samples/_common/graphics.h`, `graphics.cpp` e `log.h`;
- `include/orbis/VideoOut.h`;
- `include/orbis/_types/video.h`;
- `include/orbis/libkernel.h`;
- documentação local `docs/MD/PS4 Libraries/VideoOut.md`.

O README identifica o projeto como sample de **CPU rendering**. Seu código
aloca memória direta, registra dois buffers, escreve pixels pela CPU e
apresenta o resultado com VideoOut. O screenshot distribuído com o sample
mostra o fractal azul produzido pelo caminho de pixels que foi reutilizado.

### Tratamento de erros e recursos no sample

O sample verifica a abertura do VideoOut, a criação da event queue, a
alocação/mapeamento de memória e o registro de buffers. Em contrapartida,
ignora os retornos de `sceVideoOutAddFlipEvent`, `sceVideoOutSetFlipRate`,
`sceVideoOutSubmitFlip` e `sceVideoOutGetFlipStatus`. A rotina
`deallocateVideoMem` não é chamada pelo `main()` residente; ela também não
desmapeia a memória nem desfaz o registro/handle/event queue. O programa não
tem caminho normal de limpeza porque permanece em loop.

A variante nova mantém a sequência e os valores de alocação do sample quando
há evidência, mas verifica os retornos, valida tamanhos e executa limpeza em
caso de falha de inicialização/apresentação.

## 3. APIs e assinaturas confirmadas

As declarações abaixo vêm dos headers locais OpenOrbis v0.5.4. O sample liga
`-lc -lkernel -lc++ -lSceVideoOut`; o target novo usa esses mesmos imports,
mais o `crt1.o` local.

| API | Assinatura no header local | Uso |
|---|---|---|
| `sceVideoOutOpen` | `int32_t sceVideoOutOpen(OrbisUserServiceUserId, int32_t, int32_t, const void *)` | Abre usuário principal/barramento principal, com argumentos restantes iguais aos zeros do sample |
| `sceVideoOutGetResolutionStatus` | `int32_t sceVideoOutGetResolutionStatus(int32_t, OrbisVideoOutResolutionStatus *)` | Consulta largura e altura; não há fallback para uma resolução presumida |
| `sceVideoOutSetBufferAttribute` | `void sceVideoOutSetBufferAttribute(void *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t)` | Configura formato, tiling, aspecto, dimensões e pitch; retorna `void` |
| `sceVideoOutRegisterBuffers` | `int32_t sceVideoOutRegisterBuffers(int32_t, int32_t, void * const *, int32_t, const OrbisVideoOutBufferAttribute *)` | Registra os dois buffers no índice inicial 0 |
| `sceVideoOutSubmitFlip` | `int32_t sceVideoOutSubmitFlip(int32_t, int32_t, uint32_t, int64_t)` | Submete cada buffer em VSYNC com argumento de flip crescente |
| `sceVideoOutAddFlipEvent` | `int32_t sceVideoOutAddFlipEvent(OrbisKernelEqueue, int32_t, void *)` | Associa a event queue ao handle |
| `sceVideoOutGetFlipStatus` | `int32_t sceVideoOutGetFlipStatus(int32_t, OrbisVideoOutFlipStatus *)` | Confirma o `flipArg` apresentado |
| `sceVideoOutSetFlipRate` | `int32_t sceVideoOutSetFlipRate(int32_t, int32_t)` | Usa `ORBIS_VIDEO_OUT_FLIP_60HZ`, valor 0, conforme o sample |
| `sceVideoOutUnregisterBuffers` / `sceVideoOutClose` | `int32_t sceVideoOutUnregisterBuffers(int32_t, int)` / `int32_t sceVideoOutClose(int32_t)` | Limpeza em caso de falha |
| `sceKernelAllocateDirectMemory` | `int32_t sceKernelAllocateDirectMemory(off_t, off_t, size_t, size_t, int32_t, off_t *)` | Aloca memória direta |
| `sceKernelMapDirectMemory` | `int32_t sceKernelMapDirectMemory(void **, size_t, int32_t, int32_t, off_t, size_t)` | Mapeia a alocação para escrita pela CPU |
| `sceKernelMunmap` / `sceKernelReleaseDirectMemory` | `int32_t sceKernelMunmap(void *, size_t)` / `int32_t sceKernelReleaseDirectMemory(off_t, size_t)` | Desmapeia e libera a memória em falha |
| `sceKernelCreateEqueue` / `sceKernelWaitEqueue` / `sceKernelDeleteEqueue` | Declaradas em `orbis/libkernel.h` com tipos `OrbisKernelEqueue` | Criação, espera e remoção da fila de eventos |
| `sceKernelGetDirectMemorySize` | `size_t sceKernelGetDirectMemorySize(void)` | Limite superior de alocação, como no sample |

O sample chama `sceVideoOutOpen(ORBIS_VIDEO_USER_MAIN,
ORBIS_VIDEO_OUT_BUS_MAIN, 0, 0)`. O novo código usa os mesmos argumentos,
passando `nullptr` no último parâmetro.

## 4. Alocação e mapeamento

O sample usa:

- dois buffers;
- profundidade de 4 bytes por pixel;
- alinhamento da memória direta `0x200000` (2 MiB);
- tipo de memória `3`;
- proteção de mapeamento `0x33`;
- alocação pedida de `0xC000000` bytes;
- base de cada frame em sequência, sem padding adicional;
- pitch de `width` pixels.

A implementação calcula `row_size = width * 4`, `frame_size = row_size *
height` e aloca `2 * frame_size`, arredondado para 2 MiB. Assim preserva
alinhamento/tipo/proteção do sample sem reservar os 192 MiB fixos quando a
resolução consultada requer menos. Checa overflow antes da multiplicação,
duplicação e arredondamento.

Cada buffer começa em `video_memory` ou em `video_memory + frame_size`. A
escrita percorre cada linha e exatamente `width` pixels; o passo de linha é
`row_size`, e o `pixelPitch` passado ao VideoOut é `width`, como no sample.
Nenhum buffer é tratado como render target GNM.

## 5. Formato de pixel e pitch

Há uma divergência real na instalação:

- `include/orbis/_types/video.h` define
  `ORBIS_VIDEO_OUT_PIXEL_FORMAT_A8B8G8R8_SRGB` como `0x80002200`;
- o sample local passa `0x80000000` ao atributo de buffer e empacota pixels
  como `0x80000000 | (r << 16) | (g << 8) | b`.

Como a tarefa determina que o sample local seja a referência primária, a
implementação preserva exatamente esse par de formato/empacotamento; não
substitui um dos valores isoladamente pela constante diferente do header. O
pixel azul é `0x800000FF`, equivalente ao encoder do sample para
`Color{0, 0, 255}`. Essa escolha tem também o screenshot azul incluído na
distribuição do sample como evidência de intenção. O formato efetivo ainda
precisa de confirmação física neste console/firmware.

O sample passa tiling linear (`1`), aspecto `16:9` (`0`) e pitch em pixels
igual à largura. A nova implementação usa os enums equivalentes locais,
consulta a resolução antes de alocar e interrompe a inicialização se a
resolução for vazia ou não for 16:9, pois o header local só declara a opção
de aspecto 16:9 usada pelo sample.

## 6. Apresentação e sincronização

1. Abre o handle VideoOut.
2. Consulta largura/altura.
3. Cria event queue e associa `sceVideoOutAddFlipEvent`.
4. Aloca e mapeia memória direta.
5. Preenche ambos os buffers com o mesmo pixel azul.
6. Configura os atributos e registra os dois buffers.
7. Configura flip rate para 60 Hz.
8. Lê o `flipArg` atual, escolhe um argumento inicial diferente e alterna os
   índices 0/1; cada flip usa VSYNC e um `flipArg` distinto.
9. Consulta `sceVideoOutGetFlipStatus`; se o argumento ainda não corresponde,
   espera um evento com `sceKernelWaitEqueue` e volta a consultar.
10. Continua no loop de flips sem retornar de `main()`.

As falhas de APIs que retornam código são impressas em hexadecimal. Falhas
após a inicialização tentam desfazer o registro, destruir a fila, fechar o
handle, desmapear e liberar a memória. Depois do diagnóstico, o processo
permanece residente; não chama `exit`, `_exit` nem APIs de encerramento.

## 7. Arquivos criados/modificados

- Criado [videoout_smoke.cpp](../ps4_test/src/videoout_smoke.cpp).
- Modificado [CMakeLists.txt](../ps4_test/CMakeLists.txt):
  target `ps4_test_videoout_smoke` com `EXCLUDE_FROM_ALL`, link de VideoOut e
  target opt-in `ps4_test_videoout_smoke_self`.
- Criado este relatório.
- [package.sh](../ps4_test/package.sh) foi reutilizado sem alterações.
- Nenhum arquivo do port principal, RT64, GNM, submodules ou worktrees foi
  alterado.

## 8. Comandos de build e empacotamento

Configuração e build isolados, com target triple
`x86_64-pc-freebsd12-elf`, Clang 18.1.3, C++20, CMake 3.28.3 e Ninja 1.11.1:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-videoout-smoke-20261121/build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4

cmake --build /tmp/ps4-videoout-smoke-20261121/build \
  --target ps4_test_videoout_smoke_self --verbose
```

O comando padrão do `PkgTool.Core` Linux falhou em `pkg_build` com
`No usable version of libssl was found` (o ambiente fornece OpenSSL 3, sem
uma versão utilizável por esse executável). Sem instalar dependências, o
empacotamento foi concluído com o `PkgTool.Core.dll` que acompanha a
toolchain, pelo runtime .NET 8 já instalado e roll-forward de runtime:

```sh
TOOL=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4
OO_PKGTOOL_DLL="$TOOL/bin/windows/PkgTool.Core.dll" \
DOTNET_ROLL_FORWARD=Major \
bash /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/package.sh \
  "$TOOL" /tmp/ps4-videoout-smoke-20261121/build \
  /tmp/ps4-videoout-smoke-20261121/build/eboot_ps4_test_videoout_smoke.bin
```

O script existente preservou o Title ID e os metadados do HelloWorld e
validou o pacote. O `param.sfo` e o `icon0.png` do staging são byte a byte
iguais aos usados no build HelloWorld existente.

## 9. Imports e assembly

O ELF tem `DT_NEEDED` para `libkernel.so` e `libSceVideoOut.so`. O OELF
registra os módulos correspondentes `libkernel.prx` e
`libSceVideoOut.prx`. As relocations PLT incluem as chamadas VideoOut e
kernel usadas pelo fonte, incluindo `sceVideoOutOpen`,
`sceVideoOutGetResolutionStatus`, `sceVideoOutRegisterBuffers`,
`sceVideoOutSubmitFlip`, `sceKernelAllocateDirectMemory`,
`sceKernelMapDirectMemory` e as funções de event queue. Não há imports ou
relocations GNM.

O comando de inspeção do loop foi:

```sh
llvm-objdump-18 -d --demangle --no-show-raw-insn \
  /tmp/ps4-videoout-smoke-20261121/build/ps4_test_videoout_smoke.elf
```

Trecho relevante de `main`:

```asm
  c2: leaq   ...                    # mensagem de apresentação
  c9: callq  puts
  e1: ...                           # sceVideoOutGetFlipStatus inicial
  197: ...                          # prepara índice e flipArg
  1ac: callq sceVideoOutSubmitFlip@plt
  ...
  1ea: callq wait_for_flip
  ...
  264: jmp    0x197                 # próximo flip
```

O caminho residente segue o `puts` de apresentação até o loop que submete e
espera cada flip. `main` não contém retorno normal (`ret`) nesse caminho; o
salto volta à preparação do próximo flip. O argumento inicial é escolhido
com base no status atual para não confundir um `flipArg` antigo com a
conclusão do primeiro flip desta execução.

## 10. Validação estrutural de ELF, OELF, SELF e PKG

| Artefato | Validação |
|---|---|
| ELF | ELF64 little-endian, x86-64, PIE; compilado sem warnings na execução final |
| OELF | ELF64 x86-64, OSABI FreeBSD, `ET_SCE_DYNEXEC` (`0xfe10`), 9 program headers |
| `DT_SCE_FILENAME` | `readoelf --dynamic` informa `ps4_test_videoout_smoke.elf`; caminho relativo, sem caminho de host |
| SELF `eboot.bin` | Gerado por `create-fself`; magic `4f 15 3d 1d` (inteiro little-endian `0x1d3d154f`) |
| PKG | `pkg_validate --verbose` passou nos limites, digests, hashes e assinaturas debug (`[OK]`) |
| Estrutura interna do PKG | Contém `eboot.bin`, `sce_module/libc.prx`, `sce_module/libSceFios2.prx`, `PARAM_SFO` e `ICON0_PNG` |
| Extração | `pkg_extract` concluiu; o script comparou `eboot.bin`, os PRXs, os campos do SFO e o ícone com o staging |
| PRXs | `cmp` confirmou source do sample HelloWorld = staging = extração para ambos os módulos |
| Metadados | `TITLE_ID=BREW00083`; `CONTENT_ID=IV0000-BREW00083_00-HELLOWORLD000000`; parâmetros e ícone coincidem com o HelloWorld existente |

`readoelf` não trata o SELF como ELF diretamente; o cabeçalho SELF foi
conferido pelo magic, e o PKG foi validado e extraído pelo `PkgTool.Core`.
Essas verificações não equivalem a aceitar ou executar o SELF no console.

## 11. Artefatos e SHA-256

| Artefato | Tamanho | SHA-256 |
|---|---:|---|
| `videoout_smoke.cpp` | 10.499 bytes | `bb025a31b669067cff0acf35283b23b55a13eea429cc89f7754df85332e16577` |
| `ps4_test/CMakeLists.txt` | 7.332 bytes | `d9512201b402ebf8e9f74271b59483a26fc90c5ed367da5966752b27b3dc4cc6` |
| ELF `ps4_test_videoout_smoke.elf` | 108.400 bytes | `94caaa1313ec21f0fd103552f7488f2e914b7cbb4f6bda43c8c3386284d46f37` |
| OELF `ps4_test_videoout_smoke.oelf` | 111.344 bytes | `956f42702d846690badd8fb8e64c1492441ddb011e7eda552e254781de803cc0` |
| SELF `eboot_ps4_test_videoout_smoke.bin` | 87.520 bytes | `f4688a2bd7b34d99e8477db742c19eef10bda47198da55b3be4f81dee2178acb` |
| PKG | 6.619.136 bytes | `0a842e272a95c7104cb3690e8f94048b2602ac01c33ff6474cbc78b33985c60a` |
| `sce_sys/param.sfo` | 504 bytes | `e49d54db94fbfdc6146f8e50fd0e0d2bbed14efcd897b865b67ac63cbb52b488` |
| `sce_sys/icon0.png` | 2.949 bytes | `96d5f54c31b071a72bba1f05fcbf70c23df2a2c6b9edb2a25d8f44f05f827e63` |
| `sce_module/libc.prx` | 52.800 bytes | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `sce_module/libSceFios2.prx` | 52.816 bytes | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |

## 12. Limitações e riscos

- Não houve teste no hardware; abertura de VideoOut, resolução, memória
  direta, sincronização e cor exibida permanecem pendentes de validação
  física.
- O sample usa `0x80000000`, enquanto o header local também define
  `0x80002200`; a implementação segue o par coerente do sample e documenta
  que a validação visual no console é necessária.
- Apenas o aspecto 16:9 está implementado, como no sample e no enum local.
  Outra resolução/aspecto deixa o aplicativo residente com diagnóstico, sem
  configurar uma saída por suposição.
- Falhas de inicialização ou apresentação também deixam o processo
  residente, mas sem garantir que uma tela azul tenha sido apresentada.
- O PKG é estruturalmente validado, não instalado nem executado.
- A ferramenta nativa `PkgTool.Core` não funcionou devido à disponibilidade
  de OpenSSL; foi usado o DLL incluso com .NET já instalado, sem alteração da
  toolchain ou instalação de dependências.

## 13. Caminho do PKG e próximo teste

PKG final:

`/tmp/ps4-videoout-smoke-20261121/build/pkg-output/IV0000-BREW00083_00-HELLOWORLD000000.pkg`

Não transferi, instalei nem executei o pacote no PS4. Após revisão e
autorização, o teste físico esperado é uma tela azul sólida e persistente;
deve-se encerrar o título pelo menu do console. Nenhuma implementação GNM ou
integração RT64 foi iniciada.
