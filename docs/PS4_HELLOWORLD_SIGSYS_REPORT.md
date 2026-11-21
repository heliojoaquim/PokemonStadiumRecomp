# Diagnóstico 3 do HelloWorld PS4: SIGSYS no caminho de saída

## Conclusão

O Klog permite identificar com boa confiança o **caminho de chamada** que
estava ativo: o processo chegou à rotina importada `_exit` de `libkernel`,
depois que o código do aplicativo retornou de `main`. Isso é diferente de
identificar a instrução de sistema que causou o `SIGSYS`.

O endereço de `BrF`, interpretado como origem do branch, coincide exatamente
com `_exit@plt` no ELF fix2 quando se usa o load bias `0x400000`. `BrT` aponta
para `libkernel.sprx`, e `RIP` está 12 bytes adiante do destino informado. O
binário `libkernel.sprx` correspondente ao firmware 13.50 e seu mapa/símbolos
não estão disponíveis na instalação local da toolchain. Portanto, **não é
possível identificar a syscall nem afirmar que seja inexistente ou bloqueada**
com as evidências atuais.

Esta inspeção foi somente leitura. Nenhum código, linker, ELF, SELF, PKG,
módulo, configuração do console ou estado do Git foi alterado.

## Evidências do Klog

O Klog fornecido informa:

```text
PRX carregados:
  /app0/sce_module/libSceFios2.prx
  /app0/sce_module/libc.prx

signal: 12 (SIGSYS)
PID: 84
Processo: eboot.bin
RIP: 0x00000008000028bc
BrF: 0x000000000043f9e0
BrT: 0x00000008000028b0
R14: 0x0000000000400020
RAX: 0
```

Assim, nesta tentativa o processo ultrapassou a falha anterior de descoberta
dos módulos PRX. Isso não prova que todos os imports foram resolvidos
corretamente, mas muda o ponto mais forte de investigação para a execução do
SELF.

## Executável fix2 inspecionado

O fix2 empacota o mesmo SELF do fix1; não houve recompilação do programa entre
essas versões.

| Artefato | Evidência |
|---|---|
| PKG fix2 | SHA-256 `b9dbab39be9110047a10f3e9d35db40e3632c4bd165150ffb0688bb9200b1148` |
| `eboot.bin` / SELF | SHA-256 `8cfa40c67c18df837cb646a105ce695752d14deb6651125d474d31388cf48087`; 500.720 bytes |
| ELF de entrada | SHA-256 `5c90b287fe56b731efffb01e4d76f8429a3f83409f84836c19e02058c4052542`; ELF64 x86-64 PIE (`ET_DYN`) |
| OELF | SHA-256 `cbccc8e09d38126954727d03fa8441272b6a996c70ad10fdfdb94d8810b51d33`; ELF64 FreeBSD x86-64, `ET_SCE_DYNEXEC` (`0xfe10`) |
| SELF | Magic `0x1d3d154f`; `DT_SCE_FILENAME=ps4_test_cpp.elf` |

O `eboot.bin` do staging fix2 foi comparado byte a byte com o SELF fix1.
Portanto os endereços de código abaixo correspondem ao executável incluído no
fix2.

### Imports e relocação de saída

No ELF de entrada, `DT_NEEDED` inclui `libkernel.so`. O símbolo `_exit` é
indefinido no executável e tem uma relocação `R_X86_64_JUMP_SLOT` no GOT em
`0x6c058`. A lista de imports também contém funções POSIX/libc, por exemplo
`open`, `close`, `mmap`, `munmap`, `poll`, `_write`, `_writev` e `pthread_*`.

O código do programa em [`ps4_test/src/main.cpp`](../ps4_test/src/main.cpp):

1. cria um `std::vector<int>` com quatro valores;
2. cria um `std::span` e calcula a soma;
3. chama `std::puts`;
4. destrói o vetor e retorna `0` se a soma for 17.

Não há criação explícita de threads nem chamadas diretas a syscalls no código.
Há, contudo, inicialização da libc/C++ antes de `main`, uso de alocação para o
vetor, destruição do vetor e finalização da libc após o retorno.

## Mapeamento de BrF, BrT e RIP

O ELF é PIE e o primeiro segmento `PT_LOAD` tem VMA zero. Com load bias
`0x400000`, os endereços relevantes são:

```text
BrF 0x43f9e0 - 0x400000 = VMA 0x3f9e0
```

VMA `0x3f9e0` é exatamente o símbolo `_exit@plt` no ELF. A instrução nesse
endereço é um salto indireto pelo GOT para o import `_exit`. O bias também é
consistente com `main` em VMA `0x20`, cujo endereço carregado seria
`0x400020`, igual ao valor registrado em R14. Isso corrobora a tradução de
endereços, mas não determina o significado de R14 no contexto do Klog.

O fluxo de inicialização/finalização no ELF confirma o caminho:

```text
libc_start_main_stage2
  chama a função main
  passa o retorno de main para exit
exit
  executa finalizadores e chama _Exit
_Exit
  chama _exit@plt
_exit@plt
  salta pelo GOT para libkernel
```

O disassembly mostra a chamada indireta a `main` em VMA `0x3f8ee`, seguida
imediatamente por `exit` em `0x3f8f3`. `_Exit`, em `0xc9fc`, chama
`_exit@plt` em `0xca01`. O valor retornado pela aplicação é zero no caminho
normal.

No lado de `libkernel`, o Klog dá:

```text
BrT = 0x800000000 + 0x28b0
RIP = 0x800000000 + 0x28bc
RIP - BrT = 0x0c
```

Se `BrF` e `BrT` forem, como os rótulos sugerem, origem e destino do branch,
os dados são fortemente consistentes com o salto de `_exit@plt` para uma
rotina de `libkernel`, seguido da exceção 12 bytes depois do início desse
destino. Isso identifica o caminho de `_exit`, mas não o nome exato da função
de firmware nem a instrução em `RIP`.

RAX igual a zero não identifica sozinho uma syscall. RAX é caller-saved no ABI
x86-64 e só seria o número da syscall se a instrução interrompida e o contexto
confirmassem que o processador estava no ponto de entrada de syscall. O Klog
fornecido não inclui opcode em `RIP`, RDI, RSP, os demais registradores ou
backtrace. O argumento de saída de `_exit` é passado em EDI, não em RAX.

## O que a toolchain permite — e não permite — mapear

Não foi encontrado `libkernel.sprx`, `libkernel.prx` nem mapa de símbolos do
firmware no diretório da OpenOrbis Toolchain v0.5.4 ou no workspace.

Existe `/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/lib/libkernel.so`,
um ELF64 de 147.608 bytes usado como biblioteca de link. Ele exporta `_exit`
em VMA `0xd226`, mas o corpo disponível é um stub de link que termina em um
salto para si próprio. Esse endereço e código não correspondem ao offset
`0x28b0` informado para o `libkernel.sprx` em execução e não permitem
desassemblar `RIP=0x28bc`.

Logo, não há base local para atribuir o `SIGSYS` a uma syscall específica ou
comparar bytes de `libkernel` com o firmware 13.50.

## Hipóteses classificadas

| Hipótese | Evidência | Avaliação |
|---|---|---|
| Falha no caminho de término `_exit` | `BrF` traduz para `_exit@plt`; o fluxo normal de `main` chama `exit` → `_Exit` → `_exit` | Forte para o caminho; causa da exceção ainda desconhecida |
| Syscall de saída incompatível, rejeitada ou chamada com estado inválido | A exceção ocorre dentro de `libkernel.sprx` no caminho de `_exit` | Possível; não há opcode, número de syscall nem estado completo |
| Import `_exit` não resolvido | A execução chegou a um destino em `libkernel`, com relocação `_exit` no ELF | Menos provável como ausência total do import; binding incorreto não pode ser excluído sem mapa/core |
| Inicialização de threads como causa imediata | O código não cria threads e o endereço de origem aponta para o caminho de saída | Pouco sustentada pelos dados; imports pthread existem por causa do runtime |
| Problema específico de firmware/HEN | Nenhuma comparação de firmware ou log adicional foi fornecida | Não sustentada; não atribuído ao HEN ou firmware |

`SIGSYS` sozinho não comprova syscall inexistente. O dado que aponta para
`_exit` é o endereço `BrF` correlacionado ao PLT do ELF, não apenas o número
do sinal.

## Dados ainda necessários e próxima ação

Para identificar a operação exata, o artefato mais útil é o **coredump do PID
84** ou um dump equivalente que contenha:

- instruções/bytes em `libkernel.sprx + 0x28bc`;
- registradores completos no ponto da exceção, incluindo RAX, RDI e RSP;
- stack trace e mapa de módulos com load bias;
- build ID/hash do `libkernel.sprx` carregado.

Também seria útil o binário `libkernel.sprx` exato do firmware 13.50, junto de
símbolos ou mapa correspondentes. Sem esse binário ou o coredump, o offset não
pode ser resolvido com os stubs da toolchain.

Como experimento posterior, após autorização, um build diagnóstico que
permaneça em execução após `puts` (como o sample HelloWorld oficial) poderia
verificar se evitar o retorno de `main` evita o SIGSYS. Isso isolaria o caminho
de término, mas não identificaria por si só a syscall defeituosa. Nenhum build
ou teste desse tipo foi feito nesta etapa.
