# Correção de metadados do PKG GNM Availability

## Resultado

Foi criado e validado um novo PKG com `TITLE_ID=GNMA00001` e
`CONTENT_ID=IV0000-GNMA00001_00-AVAILSMOKE000000`. O SELF e os dois PRXs
foram reutilizados sem recompilação ou alteração. O PKG anterior foi
preservado.

## Causa provável

O PKG anterior usava `TITLE_ID=GNM000001`, com três letras e seis dígitos.
Para esta identidade foi adotado o formato de quatro letras e cinco dígitos:
`GNMA00001`. O Content ID anterior também incorporava o Title ID antigo.
Essa incompatibilidade é a causa provável do erro CE-32957-6 relatado, mas
não é possível confirmar que seja a única causa sem instalar o pacote no
console.

## Metadados anteriores e corrigidos

| Campo | PKG anterior | Novo PKG |
|---|---|---|
| `TITLE_ID` | `GNM000001` | `GNMA00001` |
| `CONTENT_ID` | `IV0000-GNM000001_00-AVAILSMOKE000000` | `IV0000-GNMA00001_00-AVAILSMOKE000000` |
| `TITLE` | `GNM Availability Smoke Test` | `GNM Availability Smoke Test` |
| `VERSION` | `1.00` | `1.00` |

O `TITLE_ID` corrigido tem quatro letras e cinco dígitos. O Content ID
corresponde ao novo Title ID. Ambos aparecem com os valores esperados no
`param.sfo` do staging e no SFO extraído do pacote. A configuração GP4 contém
o mesmo Content ID.

## Arquivos e escopo

- Criado este relatório em `docs/`.
- Criado staging separado em
  `/tmp/ps4-gnm-availability-fixed-20261121/staging/`.
- Criado GP4 com a identidade corrigida em
  `/tmp/ps4-gnm-availability-fixed-20261121/staging/GNM_AVAILABILITY_FIXED.gp4`.
- Criado o novo PKG em
  `/tmp/ps4-gnm-availability-fixed-20261121/pkg-output/`.
- Copiado o novo PKG para
  `/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/output/GNMAvailabilitySmoke_GNMA00001.pkg`.
- Não foram alterados código, CMake, `package.sh`, OpenOrbis, HelloWorld,
  VideoOut, port principal, PRXs ou imports.
- O PKG anterior e a cópia anterior em `output/GNMAvailabilitySmoke.pkg`
  foram preservados.

## Reutilização e validação

Antes do empacotamento, o SELF de origem e o `eboot.bin` do staging original
foram comparados byte a byte. A cópia para o staging novo também foi
comparada. `libc.prx` e `libSceFios2.prx` foram comparados com os arquivos do
staging original; os valores SHA-256 permaneceram idênticos.

O `PkgTool.Core` aceitou o Content ID ao gerar o pacote. `pkg_validate
--verbose` passou para o novo PKG, incluindo limites, hashes, digests e
assinaturas debug. A extração do PKG foi concluída. Após a extração:

1. `TITLE_ID=GNMA00001` e o `CONTENT_ID` novo foram lidos do SFO extraído.
2. O GP4 e o nome do PKG correspondem ao novo Content ID.
3. `eboot.bin` extraído é byte a byte idêntico ao SELF original.
4. `libc.prx` e `libSceFios2.prx` extraídos são byte a byte idênticos ao
   staging novo e ao staging original.
5. Os campos do SFO correspondem aos do staging; a comparação semântica
   excluiu `PUBTOOLINFO` e `PUBTOOLVER`, que o PkgTool adiciona no
   empacotamento.

O validador disponível é o PkgTool da OpenOrbis; ele confirmou a validade
estrutural do pacote e aceitou o Content ID. Não foi feita validação pelo
instalador da Sony nem teste no console, portanto o resultado não garante
que o erro CE-32957-6 será resolvido.

## Hashes SHA-256

| Artefato | SHA-256 |
|---|---|
| PKG anterior | `5b32775c68c1324d976f34ba82f8cb7ba8bf226f609b8e380a363d0cc6ba402e` |
| Novo `param.sfo` de staging | `e8ffe55b64993413f7d2b66d967825278a2cbb9669d5953f382580cd84debd35` |
| SELF reutilizado / `eboot.bin` do staging novo | `c6823691ae3852b38671be2bb33a178145d08d0efb13d29a3ef95441d4c9357d` |
| `libc.prx` | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `libSceFios2.prx` | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |
| Novo PKG | `b7dc642eff56e371feab29de580f9a7734a2f6e552a31940a92b384c2c4b91b3` |
| Cópia em `output/` | `b7dc642eff56e371feab29de580f9a7734a2f6e552a31940a92b384c2c4b91b3` |

## Caminhos e execução

PKG novo:

`/tmp/ps4-gnm-availability-fixed-20261121/pkg-output/IV0000-GNMA00001_00-AVAILSMOKE000000.pkg`

Cópia para transferência:

`/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/output/GNMAvailabilitySmoke_GNMA00001.pkg`

Nenhum pacote foi instalado ou executado no PS4.
