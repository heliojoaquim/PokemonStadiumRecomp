# HelloWorld PS4: encerramento explícito com `sceKernelExitProcess`

## Resultado e bloqueio

Não foi possível confirmar a declaração oficial nem o import/link de
`sceKernelExitProcess` na OpenOrbis Toolchain v0.5.4 instalada. Conforme a
restrição deste experimento, não inventei protótipo, import, biblioteca ou
alternativa de syscall. A implementação foi interrompida antes de criar o
fonte ou alterar o CMake.

Consequentemente, não foram gerados ELF, OELF, SELF ou PKG. Nenhum pacote foi
instalado ou executado no console. O diretório de build solicitado
`/tmp/ps4-helloworld-exit-explicit-20261121/build/` não existia durante a
verificação e não foi criado.

## Escopo e arquivos

O único arquivo criado nesta etapa é este relatório:

- `docs/PS4_HELLOWORLD_EXIT_EXPLICIT_REPORT.md`

Não foram criados `ps4_test/src/exit_explicit.cpp` nem targets em
`ps4_test/CMakeLists.txt`. Não foram alterados `main.cpp`, as variantes de
isolamento, `package.sh`, PRXs, configurações da toolchain ou artefatos
anteriores. Sem um binding confirmado, criar um target de teste não produziria
um experimento válido.

## Auditoria da API local

Toolchain inspecionada:

```text
/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4
```

Foram feitas buscas pelo nome exato em `include/`, `samples/`, `docs/` e no
restante da árvore da toolchain. Nenhuma ocorrência de
`sceKernelExitProcess` foi encontrada.

Também foram verificados:

- `include/orbis/libkernel.h`: contém declarações de APIs de processo, como
  `sceKernelGetProcessTime` e `sceKernelSetProcessName`, mas não declara
  `sceKernelExitProcess` nem outra função de encerramento de processo com esse
  nome.
- Exports dinâmicos de `lib/libkernel.so`: não incluem
  `sceKernelExitProcess`. O símbolo `_exit` está presente em VMA `0xd226`;
  `scePthreadExit` também existe, mas encerra uma thread e não comprova uma
  API de término de processo.
- Tabelas de símbolos dos arquivos estáticos em `lib/`: não contêm uma
  definição de `sceKernelExitProcess`.
- Exemplos e documentação locais: não foi encontrado uso ou declaração da
  função.

O `_exit` encontrado em `libkernel.so` não é evidência suficiente para
substituir a API solicitada: além de ser um símbolo diferente, a biblioteca
local é um stub de link e não confirma a assinatura, o NID, a biblioteca de
import nem o comportamento no firmware do console.

## Comparação com o experimento solicitado

O fonte de referência [`ps4_test/src/main.cpp`](../ps4_test/src/main.cpp)
termina com:

```cpp
return sum == 17 ? 0 : 1;
```

Para fazer a comparação controlada solicitada, seria necessário substituir
essa expressão por uma chamada cuja declaração e binding estejam comprovados
na toolchain. Essa comprovação não está disponível na instalação verificada;
portanto, não há diff de fonte, comando de build, análise de relocação,
assembly, SELF ou conteúdo de PKG a reportar.

## Próximo requisito para retomar

É necessário localizar na toolchain instalada uma declaração oficial e o
binding correspondente — header, biblioteca/import e símbolo/NID — ou
disponibilizar a documentação e os arquivos oficiais que comprovem esses
elementos para a versão v0.5.4. Até isso ser confirmado, não é seguro
implementar nem empacotar este experimento.

Não há evidência de que `sceKernelExitProcess` funcione ou falhe no PS4: a
variante não foi construída nem testada. O teste físico permanece pendente.
