# Relatorio da prova Vulkan/RADV isolada para PS4

Data: 2026-11-21

## Resultado

**Bloqueada antes da compilacao.** Nenhuma prova de conceito foi adicionada,
compilada, linkada, convertida para SELF, empacotada, instalada ou executada no
console.

O plano da prova era usar o sample `ps4-kit/samples/kit-test`, isolado do port e
dos targets anteriores, para exercitar identificacao do device Vulkan, draw e
apresentacao pela WSI VideoOut. O sample e uma base tecnica adequada, mas dois
bloqueios independentes impedem reutiliza-lo agora:

1. O toolchain/sysroot/Mesa exigidos pelo ps4-kit nao estao instalados neste
   ambiente.
2. O proprio ps4-kit registra que a licenca/proveniencia do WSI ainda depende de
   esclarecimento do autor (`docs/merge-notes/wsi.md`, secao "License
   situation"). A reutilizacao do WSI nao foi autorizada por evidencia
   verificavel.

Nao foi improvisada uma WSI nova nem usada a OpenOrbis v0.5.4 como substituta.

## Configuracao tentada

Foi tentada somente a configuracao CMake do sample existente, em build isolado:

```sh
cmake -S /tmp/ps4-recomp-reference-audit-20261121/ps4-kit/samples/kit-test \
  -B /tmp/ps4-vulkan-radv-smoke-20261121/build \
  -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/tmp/ps4-recomp-reference-audit-20261121/ps4-kit/toolchain/ps4-kit-toolchain.cmake \
  -DPS4_KIT_ROOT=/tmp/ps4-recomp-reference-audit-20261121/ps4-kit
```

O CMake parou na deteccao do toolchain: o `CMakeCache.txt` registra
`PS4_MODERN_CC-NOTFOUND`; a configuracao requer `clang-21`/`clang++-21` e a
toolchain OpenOrbis esperada em `/opt/pacbrew/ps4/openorbis`, incluindo
`cmake/ps4.cmake`. Esses caminhos e executaveis estao ausentes.

## Inventario do host verificado

| Ferramenta/artefato | Resultado |
|---|---|
| CMake | 3.28.3 |
| Ninja | 1.11.1 |
| Clang/Clang++ | 18.1.3 |
| LLD | 18.1.3 |
| Clang/Clang++ 21 requeridos pelo kit | Ausentes |
| Meson | Ausente |
| `glslangValidator` | Ausente |
| `/opt/pacbrew/ps4/openorbis/cmake/ps4.cmake` | Ausente |
| `/home/helio_coelho/ps4kit-build/sysroot` | Ausente |
| `/home/helio_coelho/ps4kit-build/build/mesa` | Ausente |
| OpenOrbis v0.5.4 local | `/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4`; nao validado com o kit |

Ter CMake/Ninja e Clang 18 disponiveis nao substitui os componentes ausentes.
O kit configura libc++ 21 e Mesa/RADV com patches especificos; apontar a
configuracao para o OpenOrbis local sem validar esses contratos seria
especulativo.

## Arquivos e artefatos

- Nenhum arquivo de codigo, CMake ou configuracao foi criado/modificado no
  repositorio.
- Nenhum target Vulkan/RADV foi adicionado a `ps4_test/CMakeLists.txt`.
- O unico resultado da tentativa foi o cache de configuracao incompleto em
  `/tmp/ps4-vulkan-radv-smoke-20261121/build/`.
- Nao existem ELF, OELF, SELF ou PKG desta prova para inspecionar; portanto nao
  ha imports, hashes ou conteudo de pacote a reportar.
- Nenhum pacote foi instalado e nenhum teste foi executado no PS4.

## Evidencia fisica das referencias

O README do ps4-kit descreve `kit-test` como medido no console; seus documentos
de desempenho identificam a plataforma como "base PS4, .90", sem que esta
auditoria interprete essa abreviacao como uma versao numerada. Conker-PS4 e
G-Diffuser-PS4 afirmam teste no modelo original/launch model, sem firmware
exato. opengnm-psbc declara validacao VS+PS em PS4 com firmware 9.00, mas nao e
um ICD Vulkan. Sao afirmacoes dos respectivos projetos, nao execucoes repetidas
nesta tarefa.

## Proximo passo recomendado

Antes de criar o smoke test:

1. Obter esclarecimento verificavel do autor do ps4-kit sobre a origem/licenca
   da WSI, ou escolher uma implementacao cuja licenca esteja clara e permita a
   reutilizacao.
2. Preparar o toolchain completo que o kit espera (Clang/libc++ 21, sysroot,
   Mesa/RADV e ferramentas de shader) ou auditar formalmente uma porta para
   outro toolchain antes de apontar CMake a ele.
3. Repetir a configuracao em novo diretorio isolado; so entao compilar, validar
   ELF/OELF/SELF/PKG e solicitar teste fisico.

Nenhuma etapa do port principal foi iniciada.
