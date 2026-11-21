# HelloWorld PS4: isolamento do caminho de saída

## Resultado

Foi criada uma variante que executa o mesmo cálculo e chama `std::puts` com a
mesma mensagem do HelloWorld atual, mas não retorna de `main`. Depois da
chamada de saída, ela permanece em um loop com um contador `volatile`, sem
chamadas externas, criação de threads ou alocação dinâmica no loop.

O ELF, OELF, SELF e PKG foram gerados em diretório isolado. O PKG passou por
`pkg_validate`, e os dois PRXs foram encontrados e comparados byte a byte com
os arquivos do staging. **O PKG não foi instalado nem executado no console.**

## Arquivos alterados

- [`ps4_test/src/exit_isolation.cpp`](../ps4_test/src/exit_isolation.cpp):
  novo código da variante diagnóstica.
- [`ps4_test/CMakeLists.txt`](../ps4_test/CMakeLists.txt): novo target
  `ps4_test_exit_isolation`, excluído do build padrão, e target de SELF
  independente. Usa o mesmo target `x86_64-pc-freebsd12-elf`, linker,
  bibliotecas e `create-fself` do smoke test atual.
- Este é o único documento criado nesta etapa.

O código original [`ps4_test/src/main.cpp`](../ps4_test/src/main.cpp) não foi
alterado. Seu SHA-256 após a alteração foi
`15d58f4b2822178db56bce0894b6dfbb6e47f9d1251bd47b00f6c498e6709f4a`.
Também não foram modificados `package.sh`, os PRXs, os PKGs original/fix1/fix2
ou qualquer documento além deste.

## Diferença de comportamento

A variante usa `std::array<int, 4>` em vez de `std::vector<int>`, preservando
os valores `{2, 3, 5, 7}`, o `std::span`, o `std::accumulate` e a soma 17 sem
alocação dinâmica. A mensagem continua sendo:

```text
OpenOrbis C++20 smoke test
```

Após `std::puts`, a soma determina o valor inicial de um contador
`volatile std::uint32_t`; o loop incrementa esse contador indefinidamente.
Não há `return` depois da impressão. O loop não chama sleep, syscall,
threading, polling ou outra função externa.

## Build e empacotamento executados

OpenOrbis Toolchain v0.5.4:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-helloworld-exit-isolation-20261121-1430/build \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4

cmake --build /tmp/ps4-helloworld-exit-isolation-20261121-1430/build \
  --target ps4_test_exit_isolation_self --verbose
```

O comando do `create-fself` recebeu a entrada relativa
`ps4_test_exit_isolation.elf` e gerou:

```text
/tmp/ps4-helloworld-exit-isolation-20261121-1430/build/ps4_test_exit_isolation.oelf
/tmp/ps4-helloworld-exit-isolation-20261121-1430/build/eboot_ps4_test_exit_isolation.bin
```

O empacotamento reutilizou [`ps4_test/package.sh`](../ps4_test/package.sh),
que inclui `libc.prx` e `libSceFios2.prx`:

```sh
OO_PKGTOOL_DLL=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/bin/windows/PkgTool.Core.dll \
DOTNET_ROLL_FORWARD=Major \
bash /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/package.sh \
  /home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4 \
  /tmp/ps4-helloworld-exit-isolation-20261121-1430/build \
  /tmp/ps4-helloworld-exit-isolation-20261121-1430/build/eboot_ps4_test_exit_isolation.bin
```

## Inspeção do assembly

`objdump -d --disassemble=main ps4_test_exit_isolation.elf` mostrou a chamada
de `puts` em VMA `0x85`, seguida pelo cálculo do estado do contador e pelo
loop:

```asm
  7e:  lea    ...,%rdi
  85:  call   304 <puts>
  8a:  mov    -0x2c(%rbp),%edx
  8d:  mov    $0x1,%eax
  94:  cmp    $0x11,%edx
  97:  cmove  %ecx,%eax
  9a:  mov    %eax,-0x44(%rbp)
  9d:  mov    -0x44(%rbp),%eax
  a0:  add    $0x1,%eax
  a3:  mov    %eax,-0x44(%rbp)
  a6:  jmp    9d <main+0x7d>
```

Não há `ret` nem chamada após `puts` no corpo de `main`; o salto retorna à
leitura/incremento/escrita do contador `volatile`. A tabela dinâmica não
mostrou imports de `malloc`, `operator new`, `pthread`, `sleep` ou `nanosleep`.
Isso confirma o comportamento do código gerado, não o comportamento do
firmware.

## Validação estrutural e hashes

O ELF foi reconhecido como ELF64 little-endian, x86-64 PIE (`ET_DYN`). O OELF
é ELF64 FreeBSD x86-64, `ET_SCE_DYNEXEC` (`0xfe10`). A inspeção binária
confirmou o magic SELF `0x1d3d154f`, 8 segmentos e
`DT_SCE_FILENAME=ps4_test_exit_isolation.elf`; o nome é relativo e o SELF não
contém `/home/helio_coelho/`.

| Artefato | Tamanho | SHA-256 |
|---|---:|---|
| Fonte `exit_isolation.cpp` | — | `56ec40b09213546d9050d68a850324737f66815a2da0681e08e5e21a4cb14d2f` |
| ELF `ps4_test_exit_isolation.elf` | 90.128 bytes | `14b37cb40c71f14680fd1e17c56e70dd634bc80e09b924ceb0fd76bce3906022` |
| OELF `ps4_test_exit_isolation.oelf` | 91.680 bytes | `40f80826e4e40c1b852a4a1866187e20638ed053a03a673021c14d0e33cadc12` |
| SELF `eboot_ps4_test_exit_isolation.bin` | 69.648 bytes | `b3abc20f9a4c05a8b2a541a86bc9aa17c92e6e5fb60d71ae2f13a20e4f7ab3eb` |
| PKG | 6.619.136 bytes | `b9c75f5f73ca24998d9ebbc7827eedff26f0b57ea7d842d05c65ae0664300512` |
| Staged `sce_sys/param.sfo` | 504 bytes | `e49d54db94fbfdc6146f8e50fd0e0d2bbed14efcd897b865b67ac63cbb52b488` |
| `sce_module/libc.prx` | 52.800 bytes | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `sce_module/libSceFios2.prx` | 52.816 bytes | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |

`pkg_validate` passou tanto durante o empacotamento quanto no PKG copiado para
o destino final. A extração encontrou:

```text
/uroot/sce_module/libc.prx
/uroot/sce_module/libSceFios2.prx
```

`cmp` confirmou que ambos são idênticos aos arquivos do staging. O SELF
extraído também corresponde ao eboot empacotado.

## PKG e instruções para o teste no console

O pacote diagnóstico está em:

[`output/exit-isolation/IV0000-BREW00083_00-HELLOWORLD000000.pkg`](../output/exit-isolation/IV0000-BREW00083_00-HELLOWORLD000000.pkg)

SHA-256:

```text
b9c75f5f73ca24998d9ebbc7827eedff26f0b57ea7d842d05c65ae0664300512
```

Para o teste, após autorização:

1. Copie esse arquivo para o console usando o mesmo método empregado para
   instalar o fix2.
2. Instale o PKG pela mesma interface de instalação já usada. Ele mantém
   `TITLE_ID=BREW00083`; portanto, a instalação pode atualizar/substituir o
   HelloWorld fix2 instalado. O PKG fix2 original no computador permanece
   preservado em [`output/fix2/`](../output/fix2/).
3. Inicie o aplicativo e observe se permanece aberto por pelo menos 30
   segundos ou se ocorre novamente `SIGSYS`. A tela pode permanecer preta:
   este teste não implementa uma interface gráfica nem garante que o shell do
   PS4 continue responsivo.
4. Se ocorrer falha, preserve o trecho completo do Klog, incluindo PID,
   `RIP`, `BrF`, `BrT`, registradores e módulos carregados. Se permanecer
   ativo, registre o tempo observado e feche o aplicativo pela interface
   normal do console.

## Limitações e interpretação

Este é um experimento de isolamento, não uma correção comprovada. Se o
aplicativo permanecer ativo, isso será compatível com a hipótese de que o
SIGSYS anterior ocorre no caminho normal de saída, mas não demonstrará sozinho
a syscall responsável. O programa ainda executa inicialização de libc/C++ e
chama `puts`; portanto, o teste não remove essas etapas.

O loop consome CPU continuamente e não faz sleep nem apresenta frames. Não foi
executado no PS4, e nenhuma afirmação é feita sobre responsividade da
interface. Nenhum artefato anterior foi substituído; aguardo autorização antes
do teste no console ou de qualquer correção subsequente.
