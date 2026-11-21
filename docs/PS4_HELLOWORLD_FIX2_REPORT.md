# Correção 2 do HelloWorld PS4: módulos PRX

## Escopo e resultado

O Klog do console reportou `0xa0020102 (PRX_SCE_MODULE_LOAD_ERROR)` e
explicitamente indicou a ausência de arquivos `.prx` em `/app0/sce_module`.
Esta correção modifica somente o staging/empacotamento do `ps4_test`.

O `package.sh` agora inclui no PKG os dois módulos que acompanham o HelloWorld
local da OpenOrbis Toolchain v0.5.4. O PKG foi gerado em diretório isolado,
validado com `pkg_validate` e copiado para
[`output/fix2/`](../output/fix2/). O pacote original e o PKG fix1 não foram
sobrescritos. Não houve instalação ou execução no console.

## Auditoria da instalação OpenOrbis

O caminho solicitado `target/sce_module` **não existe** nesta instalação. Não
foi inventado nem presumido. A instalação contém os módulos junto ao sample
oficial:

```text
/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/samples/hello_world/sce_module/
```

O diretório `src/modules` também contém cópias com os mesmos hashes. Para o
staging foram usadas as cópias do próprio `samples/hello_world`, não arquivos
de outro SDK ou diretório.

| Arquivo incluído | Tamanho | SHA-256 |
|---|---:|---|
| `sce_module/libc.prx` | 52.800 bytes | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `sce_module/libSceFios2.prx` | 52.816 bytes | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |

A busca na instalação encontrou esses dois nomes `.prx` distintos, repetidos
em diferentes samples; não há um diretório `target/sce_module` nesta versão.
Os arquivos têm cabeçalho SELF (`0x1d3d154f`), portanto `readelf -h` não os
interpreta como ELF simples. As cópias em `src/modules` e no sample são
byte a byte idênticas.

O Makefile do HelloWorld local declara
`LIBMODULES := $(wildcard sce_module/*)` e passa esses arquivos ao
`create-gp4`; o README do mesmo sample lista `libSceFios2.prx` e `libc.prx`.
O sample também empacota `sce_sys/about/right.sprx`, fora de `sce_module`.
Esse arquivo auxiliar não foi incluído: o Klog aponta especificamente a falta
de módulos em `/app0/sce_module`, e esta correção está restrita a esses
módulos.

## Imports e justificativa

O ELF usado pelo HelloWorld liga `libc`, `libkernel` e `libc++`, como o sample
oficial. A tabela dinâmica do OELF mostra `DT_NEEDED=[environ]`; os imports
específicos SCE são representados em metadados próprios e não são descritos
completamente por esse campo ELF genérico.

A tabela de símbolos dinâmicos contém imports POSIX/libc, entre eles
`open`, `close`, `mmap`, `munmap`, `poll`, `_write`, `_writev` e funções
`pthread_*`. Por isso, `libc.prx` é diretamente relevante ao executável e foi
incluído. O ELF não mostra chamadas diretas a Fios2; `libSceFios2.prx` foi
incluído para reproduzir o conjunto de módulos usado pelo sample oficial e
cobrir a dependência de módulo esperada por esse empacotamento. A inspeção do
ELF, isoladamente, não prova se Fios2 é uma dependência transitiva obrigatória.

## Alterações de empacotamento

Foi alterado somente [`ps4_test/package.sh`](../ps4_test/package.sh):

- verifica a presença dos dois arquivos no diretório do sample OpenOrbis;
- copia-os para o staging `sce_module/`;
- inclui ambos na lista de arquivos do GP4;
- após extrair o PKG, compara cada módulo extraído byte a byte com o staging.

Não foram alterados código-fonte, ELF/OELF, SELF, opções de linker,
`create-fself`, `sce_sys`, TITLE_ID, CONTENT_ID ou PARAM.SFO. O eboot fix2 é
idêntico ao eboot fix1. A geração ocorreu em:

```text
/tmp/ps4-helloworld-fix2-20261121-1417/build/
```

## Validação do PKG

PKG para o próximo teste autorizado:

```text
/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/output/fix2/IV0000-BREW00083_00-HELLOWORLD000000.pkg
```

`pkg_validate` aceitou os limites, hashes, digests e assinaturas (`[OK]`).
Além da validação estrutural, a extração do pacote encontrou:

```text
/uroot/sce_module/libc.prx
/uroot/sce_module/libSceFios2.prx
```

O script comparou os dois arquivos extraídos com o staging e confirmou que o
SELF extraído corresponde ao eboot fix1. O hash e o tamanho do pacote fix2 são:

```text
SHA-256: b9dbab39be9110047a10f3e9d35db40e3632c4bd165150ffb0688bb9200b1148
Tamanho: 6.619.136 bytes
```

## Comparação de PKGs e preservação

| Versão | Caminho | SHA-256 | Tamanho |
|---|---|---|---:|
| Original | `ps4_test/build/pkg-output/IV0000-BREW00083_00-HELLOWORLD000000.pkg` | `ffc97b2b15bce346c921033c1ff9b6f7bab88f13d0aaa8ee80b46dc1cc22f5e1` | 6.619.136 bytes |
| Fix1 | `output/IV0000-BREW00083_00-HELLOWORLD000000.pkg` | `8c4e9f0d00833ddcad61167fe92f2700e8de20a2615e0165663d229abcdac1ee` | 6.619.136 bytes |
| Fix2 | `output/fix2/IV0000-BREW00083_00-HELLOWORLD000000.pkg` | `b9dbab39be9110047a10f3e9d35db40e3632c4bd165150ffb0688bb9200b1148` | 6.619.136 bytes |

O eboot no fix2 manteve o hash fix1
`8cfa40c67c18df837cb646a105ce695752d14deb6651125d474d31388cf48087`; o
PARAM.SFO também permaneceu idêntico, com SHA-256
`e49d54db94fbfdc6146f8e50fd0e0d2bbed14efcd897b865b67ac63cbb52b488`.
Os hashes dos PKGs original e fix1 foram conferidos novamente após a geração
do fix2 e permanecem inalterados.

## Conclusão

O fix2 inclui os dois módulos `.prx` presentes no HelloWorld oficial da
OpenOrbis e atende ao erro específico do Klog quanto à ausência de arquivos em
`/app0/sce_module`. `pkg_validate` e a comparação dos arquivos extraídos
passaram. Isso não comprova que o console iniciará o aplicativo; a validação
de execução requer um novo teste de hardware.

O PKG está pronto em `output/fix2/`. Aguardo autorização antes de qualquer novo
teste no console.
