#!/usr/bin/env bash
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
B=/home/helio_coelho/stadiumPS4/ps4-game-build
echo "--- main dirty (scoped):"
git -C $R status --short -- ps4_game lib/N64ModernRuntime/ultramodern lib/N64ModernRuntime/librecomp docs/ps4_sdk_local_patches.md
echo "--- runtime dirty (incl. submodules):"
git -C $R/lib/N64ModernRuntime status --short
echo "--- guards per object:"
for o in ultramodern/CMakeFiles/ultramodern.dir/src/threads.cpp.obj \
         ultramodern/CMakeFiles/ultramodern.dir/src/mesgqueue.cpp.obj \
         ultramodern/CMakeFiles/ultramodern.dir/src/scheduler_tick.cpp.obj \
         ultramodern/CMakeFiles/ultramodern.dir/src/timer.cpp.obj \
         ultramodern/CMakeFiles/ultramodern.dir/src/events.cpp.obj \
         ultramodern/CMakeFiles/ultramodern.dir/src/ultra_trace.cpp.obj \
         CMakeFiles/ps4_game.dir/ps4_thread_wrap.cpp.obj \
         CMakeFiles/ps4_game.dir/main_ps4.cpp.obj; do
  u=$(llvm-nm-18 $B/$o 2>/dev/null | grep -c ' U __cxa_guard')
  z=$(llvm-nm-18 $B/$o 2>/dev/null | grep -c '_ZGV')
  echo "$o  U__cxa_guard=$u  _ZGV=$z"
done
echo "--- symbols threads.cpp.obj:"
llvm-nm-18 $B/ultramodern/CMakeFiles/ultramodern.dir/src/threads.cpp.obj | grep -E 'g_thr_|g_no_runnable|dump_ultra'
echo "--- symbols mesgqueue.cpp.obj:"
llvm-nm-18 $B/ultramodern/CMakeFiles/ultramodern.dir/src/mesgqueue.cpp.obj | grep -E 'g_blocked|psr_guest'
echo "--- symbols ps4_thread_wrap.cpp.obj:"
llvm-nm-18 $B/CMakeFiles/ps4_game.dir/ps4_thread_wrap.cpp.obj | grep -E 'g_first|g_aff|ZGV|scePthread'
echo "--- ZGV in scheduler/timer/events:"
for o in ultramodern/CMakeFiles/ultramodern.dir/src/scheduler_tick.cpp.obj ultramodern/CMakeFiles/ultramodern.dir/src/timer.cpp.obj ultramodern/CMakeFiles/ultramodern.dir/src/events.cpp.obj; do
  echo "== $o"; llvm-nm-18 $B/$o | grep -E '_ZGV' | head -12
done
echo "--- static locals in scheduler_tick.cpp:"
grep -n "static " $R/lib/N64ModernRuntime/ultramodern/src/scheduler_tick.cpp | head -20
