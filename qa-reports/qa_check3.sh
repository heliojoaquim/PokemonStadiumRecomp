#!/bin/bash
B=/home/helio_coelho/stadiumPS4/ps4-game-build
cd $B
echo "== PLT-level raw references (must be 0 for raw pthread_once; pthread_create only inside wrap):"
grep -c 'pthread_once@plt' /tmp/psr_disasm.txt
grep 'call.*pthread_create@plt' /tmp/psr_disasm.txt | wc -l
grep 'call.*pthread_create@plt' /tmp/psr_disasm.txt | head -5
echo "== budget/ps4trace guard symbols in wrap/trace TUs:"
for f in CMakeFiles/ps4_game.dir/ps4_thread_wrap.cpp.obj ultramodern/CMakeFiles/ultramodern.dir/src/threads.cpp.obj ultramodern/CMakeFiles/ultramodern.dir/src/events.cpp.obj librecomp/CMakeFiles/librecomp.dir/src/recomp.cpp.obj; do
  echo "-- $f"
  llvm-nm-18 "$f" | grep -E 'budget|ps4trace|_ZGV|__cxa_guard' || echo "   (none)"
done
echo "== ps4_game image: budget / ps4trace / _ZGV symbols"
llvm-nm-18 ps4_game | grep -E 'ps4trace|budget' | head
echo "== compile commands for changed TUs"
ninja -t commands ps4_game > /tmp/psr_cmds.txt 2>/dev/null
grep -E 'ps4_thread_wrap\.cpp|threads\.cpp|recomp\.cpp' /tmp/psr_cmds.txt | grep -E ' -c ' | head -5 | cut -c1-400
