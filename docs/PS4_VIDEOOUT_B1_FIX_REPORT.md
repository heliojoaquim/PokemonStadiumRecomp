# Correção B1 — vida útil de `OrbisVideoOutBufferAttribute`

## Causa original

`initialize()` construía `OrbisVideoOutBufferAttribute` como variável local e
passava seu endereço para `sceVideoOutRegisterBuffers`. A variável deixava de
existir quando `initialize()` retornava, enquanto os buffers continuavam
registrados e o aplicativo permanecia no loop principal. O sample OpenOrbis
mantém o atributo como membro de `Scene2D`.

## Arquivos alterados

- [videoout_smoke.cpp](../ps4_test/src/videoout_smoke.cpp)
- [PS4_VIDEOOUT_SMOKE_STATIC_REVIEW.md](./PS4_VIDEOOUT_SMOKE_STATIC_REVIEW.md)
- Este relatório.

Não foram alterados CMake, `package.sh`, outros testes ou o port principal.

## Estratégia de persistência

`OrbisVideoOutBufferAttribute buffer_attribute{}` agora é membro de
`VideoOutState` ([`videoout_smoke.cpp:19`](../ps4_test/src/videoout_smoke.cpp#L19),
[`videoout_smoke.cpp:35`](../ps4_test/src/videoout_smoke.cpp#L35)).
`VideoOutState` não pode ser copiado nem movido, por meio de operações
explicitamente deletadas ([`videoout_smoke.cpp:21`](../ps4_test/src/videoout_smoke.cpp#L21),
[`videoout_smoke.cpp:23`](../ps4_test/src/videoout_smoke.cpp#L23)).

O objeto `state` é criado em `main()` e passado por referência para
`initialize()` e `cleanup()` ([`videoout_smoke.cpp:92`](../ps4_test/src/videoout_smoke.cpp#L92),
[`videoout_smoke.cpp:269`](../ps4_test/src/videoout_smoke.cpp#L269),
[`videoout_smoke.cpp:273`](../ps4_test/src/videoout_smoke.cpp#L273)). Não há
cópia ou movimento do estado no fluxo. No caminho de sucesso, `main()` fica
no loop de apresentação. No caminho de falha, `cleanup()` chama
`sceVideoOutUnregisterBuffers` antes de retornar ao loop residente
([`videoout_smoke.cpp:48`](../ps4_test/src/videoout_smoke.cpp#L48),
[`videoout_smoke.cpp:261`](../ps4_test/src/videoout_smoke.cpp#L261)).
Assim, o membro continua vivo durante o registro e durante o desregistro.

## Valores e endereço registrados

Os valores não mudaram:

| Campo | Valor usado |
|---|---|
| Formato | `kSamplePixelFormat` = `0x80000000u` |
| Tiling | `ORBIS_VIDEO_OUT_TILING_MODE_LINEAR` = `1` |
| Aspecto | `ORBIS_VIDEO_OUT_ASPECT_RATIO_16_9` = `0` |
| Largura e altura | Valores consultados em `resolution` |
| Pitch | `resolution.width` |

`sceVideoOutSetBufferAttribute` agora grava diretamente em
`state.buffer_attribute`; `sceVideoOutRegisterBuffers` recebe o mesmo membro
([`videoout_smoke.cpp:203`](../ps4_test/src/videoout_smoke.cpp#L203),
[`videoout_smoke.cpp:217`](../ps4_test/src/videoout_smoke.cpp#L217)).
O formato dos pixels, a alocação, o pitch, a sincronização e a apresentação
não foram alterados.

## Diff resumido

- Adicionado `buffer_attribute` persistente a `VideoOutState`.
- Deletadas cópia e movimentação de `VideoOutState` para preservar a
  estabilidade do endereço do membro.
- Substituído o atributo local pelo membro em `SetBufferAttribute` e
  `RegisterBuffers`.
- Atualizado o relatório estático: B1 está resolvido; R1–R4 permanecem em
  aberto.

## Validação e limitações abertas

Foi inspecionado o código e o fluxo de referências ao estado. Não foi
executado build, geração de ELF/SELF/PKG, instalação ou teste no console,
conforme solicitado.

R1 (formato de pixel/canais), R2 (status inicial e espera), R3 (tratamento de
falhas durante limpeza) e R4 (alinhamento individual e unidade de pitch)
continuam sem alteração e sem nova investigação nesta tarefa. A correção B1
não comprova o funcionamento do VideoOut no hardware.
