# HelloWorld PS4: runtime C/C++ e caminho de saída

## Conclusão

As evidências sustentam que o SIGSYS original ocorreu no caminho normal de
finalização: o Klog registrou `BrF=0x43f9e0`, que, com load bias `0x400000`,
corresponde exatamente a `_exit@plt` no ELF original. O fluxo do runtime
chama `exit` após `main` retornar; `exit` chama `_Exit`, e `_Exit` chama
`_exit@plt`. O destino informado pelo Klog fica em `libkernel.sprx`.

O teste informado pelo usuário — a variante sem retorno de `main` permaneceu
aberta sem SIGSYS durante o período observado — é consistente com essa
hipótese. Ele não identifica, contudo, a instrução nem a syscall que gerou o
sinal. Além disso, a variante substituiu `std::vector` por `std::array`,
reduzindo alocação e imports; portanto, o teste não variou somente o retorno
de `main`.

**Não há evidência suficiente para corrigir o binding de `_exit` ou atribuir a
falha a uma syscall específica.** O único comportamento mínimo respaldado
para um smoke test que deve permanecer aberto é não retornar de `main`, como
faz o sample OpenOrbis. Isso evita o caminho de saída; não corrige nem explica
uma falha de encerramento normal.

Esta investigação foi somente leitura. Nenhum build, empacotamento,
instalação, edição de código ou mudança de Git foi feito nesta etapa. O único
arquivo criado é este relatório.

## Sample oficial OpenOrbis

Arquivos locais inspecionados:

```text
/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/samples/hello_world/
```

O `hello_world/hello_world/main.cpp` declara um `std::stringstream` global,
desativa buffering de `stdout`, escreve mensagens com `DEBUGLOG`, chama
`sceKernelUsleep(2 * 1000000)` e depois entra em `for (;;) {}`. Não chama
`return`, `exit`, `_Exit` nem `sceKernelExitProcess`.

O Makefile Linux usa:

```make
LIBS   := -lc -lkernel -lc++
CFLAGS := --target=x86_64-pc-freebsd12-elf -fPIC -funwind-tables -c ...
LDFLAGS := -m elf_x86_64 -pie --script $(TOOLCHAIN)/link.x \
           --eh-frame-hdr -L$(TOOLCHAIN)/lib $(LIBS) \
           $(TOOLCHAIN)/lib/crt1.o
```

Ele compila com `clang++`, liga o ELF PIE por `ld.lld`, `link.x` e `crt1.o`,
e executa `create-fself` para produzir o OELF/SELF. O Makefile não documenta
uma restrição que proíba retornar de `main`; o comportamento observado do
sample é permanecer em execução.

O README do sample lista `libc`, `libkernel` e `libc++`. O GP4 empacota
`libc.prx` e `libSceFios2.prx` em `sce_module/`, além de
`sce_sys/about/right.sprx`. O fix2 inclui os dois módulos de `sce_module`;
o Klog do usuário confirma que ambos foram carregados.

## Componentes do runtime e origem dos símbolos

As origens foram conferidas em `lib/crt1.o`, `lib/libc.a`,
`lib/libc++.a`, `lib/libkernel.so` e nos símbolos do ELF final.

| Símbolo | Origem observada | Papel no fluxo |
|---|---|---|
| `main` | `ps4_test/src/main.cpp` ou `src/exit_isolation.cpp` | Código do aplicativo |
| `_start`, `_start_ps4_c` | `lib/crt1.o` | Entry point; prepara argumentos e transfere para `__libc_start_main` |
| `__libc_start_main`, `libc_start_main_stage2` | `libc.a:__libc_start_main.lo` | Inicializa libc, executa inicializadores, chama `main` e encaminha seu retorno para `exit` |
| `exit` | `libc.a:exit.lo` | Executa finalizadores/rotinas de saída e chama `_Exit` |
| `_Exit` | `libc.a:_Exit.lo` | Encaminha o status para o import `_exit` |
| `_exit` | Import indefinido do ELF; símbolo exportado pelo stub de link `libkernel.so` | Destino dinâmico esperado em `libkernel.prx` |
| `puts` | `libc.a:puts.lo` | Saída do HelloWorld; ligado dentro do executável, não é uma relocação PLT dinâmica |
| funções C++/STL | `libc++.a` e código gerado pelo Clang | Implementam as operações C++ usadas pelo aplicativo; não implementam o startup C acima |

O `crt1.o` referencia `main`, `_init`, `_fini` e `__libc_start_main`. No
binário final, `libc_start_main_stage2` chama `__libc_start_init`, chama
`main` indiretamente e passa o valor retornado para `exit`. A função `exit`
chama `__funcs_on_exit`, `__libc_exit_fini`, `__stdio_exit` e, por fim,
`_Exit`. `_Exit` chama `_exit@plt`.

Assim, `main`, `exit`, `_Exit` e `_exit` não são implementados pela mesma
biblioteca: `main` é do aplicativo; `exit` e `_Exit` vêm de `libc.a`; `_exit`
é um import ligado ao módulo kernel.

### Documentação local e exemplos

- O documento OpenOrbis `docs/MD/PS4 Libraries/Libkernel.md` descreve
  `libkernel` como fornecedora de wrappers de syscalls, threading e outras
  APIs. Lista `sceKernelUsleep`, mas não descreve `_exit` nem uma restrição
  específica sobre retorno de `main`.
- `docs/MD/OELF Specification/PS4 ELF Specification - Dynlib Data.md`
  descreve os imports NID e mostra `exit()` e `atexit()` como funções de
  libc em seu exemplo. Não afirma que a saída normal seja proibida.
- O sample oficial local usa `sceKernelUsleep` seguido de loop infinito.
  Outros samples também preferem loops de execução persistente; isso é
  convenção dos exemplos, não prova de que `exit` seja inválido.

Não foi encontrada nos documentos locais uma recomendação explícita sobre
encerrar normalmente uma aplicação de usuário PS4.

## ELF, OELF, SELF e imports

Artefatos comparados:

| Variante | ELF | OELF | SELF/`eboot.bin` |
|---|---|---|---|
| Original | `ps4_test/build/ps4_test_cpp.elf` | `ps4_test/build/ps4_test_cpp.oelf` | `ps4_test/build/eboot_ps4_test_cpp.bin` |
| Fix1 | `/tmp/ps4-helloworld-fix1-20261121-1343/build/ps4_test_cpp.elf` | Mesmo diretório, `ps4_test_cpp.oelf` | Mesmo diretório, `eboot_ps4_test_cpp.bin` |
| Fix2 | Reutiliza o ELF/OELF do fix1 | Reutiliza o OELF do fix1 | O `eboot.bin` do fix2 é byte a byte idêntico ao SELF fix1 |
| Exit isolation | `/tmp/ps4-helloworld-exit-isolation-20261121-1430/build/ps4_test_exit_isolation.elf` | Mesmo diretório, `ps4_test_exit_isolation.oelf` | Mesmo diretório, `eboot_ps4_test_exit_isolation.bin` |

O ELF original e o ELF fix1 têm SHA-256 idêntico
`5c90b287fe56b731efffb01e4d76f8429a3f83409f84836c19e02058c4052542`.
O fix1 alterou `DT_SCE_FILENAME`, não o código. O SELF fix2 tem o mesmo SHA
do SELF fix1: `8cfa40c67c18df837cb646a105ce695752d14deb6651125d474d31388cf48087`.
O ELF exit-isolation é diferente (`14b37cb40c71f14680fd1e17c56e70dd634bc80e09b924ceb0fd76bce3906022`).

### Dependência e relocação de `_exit`

| Propriedade | Original | Fix1 / Fix2 | Exit isolation |
|---|---|---|---|
| ELF `DT_NEEDED` | `libkernel.so` | `libkernel.so` | `libkernel.so` |
| Símbolo dinâmico `_exit` | Indefinido | Indefinido | Indefinido |
| Relocação | `R_X86_64_JUMP_SLOT`, GOT `0x6c058` | Igual; fix2 usa o mesmo SELF do fix1 | `R_X86_64_JUMP_SLOT`, GOT `0x6c048` |
| Informação de versão ELF | Nenhuma | Nenhuma | Nenhuma |
| Símbolos de saída definidos no ELF | `exit`, `_Exit`, `puts` | Igual | `exit`, `_Exit`, `puts` |

A tabela SCE do OELF foi decodificada pela string table indicada por
`DT_SCE_STRTAB`: o módulo importado é `libkernel.prx`, com nome de módulo
`libkernel`. O `DT_SCE_FILENAME` original contém o caminho absoluto anterior;
fix1/fix2 usam `ps4_test_cpp.elf`, e exit-isolation usa
`ps4_test_exit_isolation.elf`.

O `readelf -d` genérico exibe `[environ]` para o `DT_NEEDED` do OELF porque
interpreta o índice com a string table ELF comum. A tabela SCE precisa ser
interpretada com seu `DT_SCE_STRTAB`; nessa tabela o nome é `libkernel.prx`.
Isso não altera o resultado do ELF de entrada, cujo `DT_NEEDED` é
`libkernel.so`.

O ELF original/fix1 importa também símbolos de libc e pthread, como
`mmap`, `munmap`, `madvise`, `pthread_once` e `pthread_mutex_*`, associados ao
uso de `std::vector` e ao runtime C++. Exit-isolation mantém `_exit` no ELF
por causa do código de startup/saída ligado, mas sua tabela dinâmica não tem
os imports de alocação/pthread do original. A variante usa `std::array` em
vez de `std::vector`; portanto, a diferença de comportamento não isola
somente o retorno de `main`.

## Correlação com o Klog e o teste no console

No ELF original, `_exit@plt` está em VMA `0x3f9e0`. Com load bias
`0x400000`, seu endereço de execução é `0x43f9e0`, igual ao `BrF` fornecido.
O primeiro comando dessa entrada PLT salta pelo GOT para o import `_exit`.
O valor de R14 (`0x400020`) também coincide com o endereço carregado de
`main`, que está em VMA `0x20`; isso corrobora o bias, sem definir o papel de
R14 no Klog.

O Klog registra `BrT=0x8000028b0` e `RIP=0x8000028bc`, isto é, RIP está
`0xc` bytes depois do destino informado, dentro de `libkernel.sprx`. Isso é
consistente com a transferência de `_exit@plt` para uma rotina do módulo
kernel. Não identifica o nome da rotina nem a instrução no RIP.

O usuário informou que, no PS4 com firmware 13.50, exit-isolation permaneceu
aberto sem SIGSYS durante o período observado. Como essa variante não retorna
de `main`, ela não percorre `exit` → `_Exit` → `_exit`. O resultado reforça a
hipótese do caminho de saída, mas não prova sozinho a causa: a variante
também não executa a alocação/destruição de `std::vector` do original.

## O que permanece desconhecido

O `libkernel.so` da toolchain é uma biblioteca de link, não o
`libkernel.sprx` do firmware. O stub local exporta `_exit` em VMA `0xd226`,
mas seu corpo é um loop placeholder; esse endereço não pode ser usado para
desassemblar `libkernel.sprx + 0x28bc`. Não foi encontrado o binário do módulo
de firmware nem mapa/símbolos correspondente na toolchain/workspace.

`SIGSYS` e `RAX=0` não bastam para inferir um número de syscall. Faltam o
coredump ou dados equivalentes com os bytes em `RIP`, o conjunto completo de
registradores (incluindo RDI/RSP), stack trace, mapa de módulos/load bias e
identificação exata do `libkernel.sprx` carregado. Não há evidência para
atribuir a falha ao firmware 13.50 ou ao HEN.

## Proposta mínima

Para um smoke test que precisa permanecer aberto, o comportamento da variante
exit-isolation — imprimir e permanecer em loop — é coerente com o sample
oficial e evita o caminho de saída observado. Isso é uma escolha de ciclo de
vida, não uma correção demonstrada de `_exit`.

Não há evidência suficiente para alterar o binding, substituir `_exit` por
outra API ou implementar um wrapper de syscall. Para isolar causalidade em um
experimento futuro, seria necessário variar somente o retorno de `main`
mantendo o cálculo original com `std::vector`, ou obter o coredump e o
`libkernel.sprx` exatos do firmware 13.50. Nenhuma dessas ações foi executada
nesta etapa.
