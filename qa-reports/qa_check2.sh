#!/bin/bash
B=/home/helio_coelho/stadiumPS4/ps4-game-build
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
cd $B
echo "== ps4_thread_wrap object + mtimes"
ls -la --time-style=full-iso CMakeFiles/ps4_game.dir/ps4_thread_wrap.cpp.obj
ls -la --time-style=full-iso $R/ps4_game/ps4_thread_wrap.cpp
echo "== TUs (.obj) with U __cxa_guard* references:"
n=0; bad=0
find . -name '*.obj' -print0 | while IFS= read -r -d '' f; do
  c=$(llvm-nm-18 "$f" 2>/dev/null | grep -cE ' U __cxa_guard')
  if [ "$c" != "0" ]; then echo "  GUARD_U $f = $c"; fi
done
echo "  (end guard scan)"
echo "== TUs (.obj) with U pthread_once / pthread_create:"
find . -name '*.obj' -print0 | while IFS= read -r -d '' f; do
  c=$(llvm-nm-18 "$f" 2>/dev/null | grep -cE ' U pthread_(once|create)$')
  if [ "$c" != "0" ]; then echo "  $f refs=$c"; fi
done
echo "  (end pthread scan)"
echo "== guard defs/refs in threads/events/recomp/trace TUs:"
for f in $(find . -name '*.obj' | grep -E 'threads|events|recomp|ps4_thread_wrap|ps4_trace' ); do
  echo "  $f:"; llvm-nm-18 "$f" | grep -E '__cxa_guard|guard variable|_ZGV' | sed 's/^/     /'
done
echo "== local/global static guard vars (_ZGV) in ps4_game image:"
llvm-nm-18 ps4_game | grep -c '_ZGV'
llvm-nm-18 ps4_game | grep '_ZGV' | head -20
echo "== disasm: who calls __wrap_pthread_create (0xb830), __wrap_pthread_once (0xbb00), pthread_create (0x8f90)"
objdump -d --no-show-raw-insn ps4_game > /tmp/psr_disasm.txt 2>/dev/null
echo "  calls to __wrap_pthread_create:"; grep -c 'call.*<__wrap_pthread_create>' /tmp/psr_disasm.txt
echo "  calls to __wrap_pthread_once:"; grep -c 'call.*<__wrap_pthread_once>' /tmp/psr_disasm.txt
echo "  calls to pthread_create:"; grep -c 'call.*<pthread_create>' /tmp/psr_disasm.txt
echo "  calls to pthread_once (raw):"; grep -c 'call.*<pthread_once>' /tmp/psr_disasm.txt
echo "== __wrap_pthread_create body (call targets):"
awk '/<__wrap_pthread_create>:/{p=1} p&&/^$/{exit} p' /tmp/psr_disasm.txt | grep -E 'call|jmp.*<' | head -40
echo "== __wrap_pthread_once body (call targets):"
awk '/<__wrap_pthread_once>:/{p=1} p&&/^$/{exit} p' /tmp/psr_disasm.txt | grep -E 'call|jmp.*<' | head -40
echo "== pthread_create (orbis interposer) call targets (recursion check):"
awk '/<pthread_create>:/{p=1} p&&/^$/{exit} p' /tmp/psr_disasm.txt | grep -E 'call' | head -40
echo "== pthread_create symbol count in image:"
llvm-nm-18 ps4_game | grep -E ' pthread_create$| __wrap_pthread'
