# HelloWorld PS4: isolamento exclusivo do retorno de `main`

## Resultado

Foi criada uma variante que preserva o código do HelloWorld original até e
incluindo `std::puts`, inclusive o `std::vector`, o `std::span`, os valores e
o `std::accumulate`. Após imprimir, ela avalia a mesma condição da soma e
permanece em loop com um contador `volatile`, sem retornar de `main`.

ELF, OELF, SELF e PKG foram gerados no diretório isolado
`/tmp/ps4-helloworld-exit-isolation2-20261121/build/`. O PKG passou por
`pkg_validate`; os PRXs no PKG foram comparados byte a byte com os arquivos
originais do sample OpenOrbis e com os arquivos extraídos do próprio PKG.

**O pacote não foi instalado nem executado no console.** Aguardo autorização
antes do teste físico.

## Arquivos e escopo

Arquivos do workspace criados ou alterados nesta etapa:

- [`ps4_test/src/exit_isolation2.cpp`](../ps4_test/src/exit_isolation2.cpp):
  novo fonte da variante.
- [`ps4_test/CMakeLists.txt`](../ps4_test/CMakeLists.txt): target
  `ps4_test_exit_isolation2` e target opt-in
  `ps4_test_exit_isolation2_self`, ambos fora do build padrão.
- Este relatório.

Não foram alterados `ps4_test/src/main.cpp`,
`ps4_test/src/exit_isolation.cpp` ou `ps4_test/package.sh`. Os artefatos
original, fix1, fix2 e exit-isolation não foram sobrescritos. A variante
usa o mesmo Title ID, mas o novo PKG está em um diretório diferente.

## Comparação com `main.cpp`

O diff do novo fonte contra `ps4_test/src/main.cpp` mostra somente a
substituição do retorno após `puts`:

```diff
     std::puts("OpenOrbis C++20 smoke test");
-    return sum == 17 ? 0 : 1;
+
+    volatile unsigned spin = sum == 17 ? 0U : 1U;
+    for (;;) {
+        spin = spin + 1U;
+    }
```

Os includes também são os mesmos. O vetor `{2, 3, 5, 7}`, a construção do
`span`, a chamada a `accumulate`, a soma e a mensagem permanecem idênticos.
A condição `sum == 17` continua avaliada; seu resultado inicializa o contador.
O vetor continua fazendo a alocação que já ocorria no original, antes de
`puts`; o loop não adiciona alocação.

## Build e empacotamento

Toolchain usada: OpenOrbis v0.5.4 em
`/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4`.

Configuração isolada:

```sh
cmake -S /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test \
  -B /tmp/ps4-helloworld-exit-isolation2-20261121/build \
  -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-toolchain.cmake \
  -DOO_PS4_TOOLCHAIN=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4
```

Build somente do target diagnóstico:

```sh
cmake --build /tmp/ps4-helloworld-exit-isolation2-20261121/build \
  --target ps4_test_exit_isolation2_self --verbose
```

O comando executado para gerar o OELF/SELF foi:

```sh
/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/bin/linux/create-fself \
  -in=ps4_test_exit_isolation2.elf \
  -out=/tmp/ps4-helloworld-exit-isolation2-20261121/build/ps4_test_exit_isolation2.oelf \
  --eboot=/tmp/ps4-helloworld-exit-isolation2-20261121/build/eboot_ps4_test_exit_isolation2.bin \
  --paid=0x3800000000000011
```

A entrada é relativa e o comando foi executado a partir do diretório de build.
O empacotamento reutilizou `ps4_test/package.sh` sem alterá-lo:

```sh
OO_PKGTOOL_DLL=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4/bin/windows/PkgTool.Core.dll \
DOTNET_ROLL_FORWARD=Major \
bash /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/package.sh \
  /home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4 \
  /tmp/ps4-helloworld-exit-isolation2-20261121/build \
  /tmp/ps4-helloworld-exit-isolation2-20261121/build/eboot_ps4_test_exit_isolation2.bin
```

## Inspeção do assembly

Comando usado:

```sh
objdump -d --demangle --disassemble=main \
  /tmp/ps4-helloworld-exit-isolation2-20261121/build/ps4_test_exit_isolation2.elf
```

O assembly mostra a chamada de `puts` em `0xd7`. Em seguida, a condição da
soma inicializa o contador, e o caminho normal executa apenas leitura,
incremento e escrita do contador `volatile`, voltando ao início do loop:

```asm
  d7: call   1174 <puts>
  e1: mov    -0x60(%rbp),%edx
  e4: mov    $0x1,%eax
  eb: cmp    $0x11,%edx
  ee: cmove  %ecx,%eax
  f1: mov    %eax,-0x74(%rbp)
  f4: mov    -0x74(%rbp),%eax
  f7: add    $0x1,%eax
  fa: mov    %eax,-0x74(%rbp)
  fd: jmp    f4 <main+0xd4>
```

Não há `ret` no caminho normal. O disassembly também contém um bloco de
limpeza de exceção depois do salto incondicional do loop; ele não é alcançado
no fluxo normal. Não há chamadas nem syscalls no corpo do loop.

## Validação estrutural e do PKG

- ELF: ELF64 little-endian, x86-64, PIE (`ET_DYN`).
- OELF: ELF64 x86-64, tipo OpenOrbis `ET_SCE_DYNEXEC` (`0xfe10`).
- SELF: magic inicial `4f 15 3d 1d` (inteiro little-endian
  `0x1d3d154f`).
- OELF: `DT_SCE_FILENAME=ps4_test_exit_isolation2.elf`; caminho relativo e
  nenhuma ocorrência de `/home/helio_coelho/` no OELF.
- ELF: `DT_NEEDED=libkernel.so`; `_exit` permanece como import com
  relocação `R_X86_64_JUMP_SLOT` em `0x6c058`, proveniente do runtime ligado.
- PKG: `pkg_validate --verbose` concluiu sem erro; todas as verificações de
  limites, digests, hashes e assinaturas debug reportaram `[OK]`.
- Extração: contém `/uroot/eboot.bin`,
  `/uroot/sce_module/libc.prx` e
  `/uroot/sce_module/libSceFios2.prx`.
- `cmp` confirmou correspondência byte a byte entre cada PRX do sample
  OpenOrbis, do staging e da extração do PKG.

O script de empacotamento também comparou o SELF extraído com o `eboot.bin`
de staging e validou os metadados do `param.sfo`.

## Artefatos e SHA-256

| Artefato | Tamanho | SHA-256 |
|---|---:|---|
| Fonte `exit_isolation2.cpp` | — | `28f4cb4ec658f30123f05c9182276aa67aa877e3c0b18751a527f7a20944488e` |
| `ps4_test/CMakeLists.txt` | — | `fac5e3219c775eda99687c000c90eeb9c1c971234133c3f9e04510937de73a74` |
| ELF `ps4_test_exit_isolation2.elf` | 735.472 bytes | `49b11d430d08fc694f435e87465b44ad327759c9c7e5d7aa20bacfde5ddc876f` |
| OELF `ps4_test_exit_isolation2.oelf` | 773.696 bytes | `b089f671afcee4e278a304aae6558b39cbe33eb83fd5fadd5134347eb72ad120` |
| SELF `eboot_ps4_test_exit_isolation2.bin` | 500.736 bytes | `a8bd38f1f8747157e3f5b099a65af64b52f1b5e4ea107e5d2bdc4e22671558f9` |
| PKG | 6.619.136 bytes | `f5f55a1b19cee24bca66d4977b0ba755ee8f9248a0e1531ad2385b58745c9ba9` |
| `sce_sys/param.sfo` | 504 bytes | `e49d54db94fbfdc6146f8e50fd0e0d2bbed14efcd897b865b67ac63cbb52b488` |
| `sce_sys/icon0.png` | 2.949 bytes | `96d5f54c31b071a72bba1f05fcbf70c23df2a2c6b9edb2a25d8f44f05f827e63` |
| `sce_module/libc.prx` | 52.800 bytes | `39ad53672bb0b14895f8465eb1619478ab935f5afe5dbf69c15f02cfc0a75ce6` |
| `sce_module/libSceFios2.prx` | 52.816 bytes | `3f8236c5996cf8e9917b8d27706d9743f6603d89de3b9859eacbb9f466b19c01` |

Os hashes conhecidos dos pacotes anteriores permanecem iguais:

| Pacote anterior | SHA-256 após esta etapa |
|---|---|
| Original (`ps4_test/build/pkg-output/`) | `ffc97b2b15bce346c921033c1ff9b6f7bab88f13d0aaa8ee80b46dc1cc22f5e1` |
| Fix1 (`output/`) | `8c4e9f0d00833ddcad61167fe92f2700e8de20a2615e0165663d229abcdac1ee` |
| Fix2 (`output/fix2/`) | `b9dbab39be9110047a10f3e9d35db40e3632c4bd165150ffb0688bb9200b1148` |
| Exit-isolation (`output/exit-isolation/`) | `b9c75f5f73ca24998d9ebbc7827eedff26f0b57ea7d842d05c65ae0664300512` |

Os fontes `main.cpp` e `exit_isolation.cpp` e o script `package.sh` também
mantiveram seus hashes anteriores. Nenhum pacote anterior foi sobrescrito.

## PKG e instruções para teste

PKG diagnóstico:

```text
/tmp/ps4-helloworld-exit-isolation2-20261121/build/pkg-output/IV0000-BREW00083_00-HELLOWORLD000000.pkg
```

SHA-256:

```text
f5f55a1b19cee24bca66d4977b0ba755ee8f9248a0e1531ad2385b58745c9ba9
```

Após autorização para o teste físico:

1. Copie esse PKG para o PS4 pelo mesmo método usado para o fix2.
2. Instale pela mesma interface de instalação já usada. O pacote mantém
   `TITLE_ID=BREW00083`, portanto pode atualizar/substituir o aplicativo
   atualmente instalado; os arquivos anteriores no computador permanecem
   preservados.
3. Inicie o aplicativo. A tela preta é esperada. Observe se permanece aberto
   sem SIGSYS por pelo menos 30 segundos.
4. Preserve o trecho completo do Klog, incluindo PID, `RIP`, `BrF`, `BrT`,
   registradores e módulos carregados. Se permanecer aberto, registre o
   tempo observado.

## Limitações

Este teste altera somente o comportamento após `puts` no código-fonte, mas
continua sujeito a diferenças de geração e ao runtime do console. O loop
consome CPU continuamente, não renderiza e não garante que o shell do PS4
permaneça responsivo. O PKG não foi instalado nem testado no console; a
compilação e a validação estrutural não demonstram compatibilidade de execução
com o firmware. Aguardo autorização antes do teste físico.
