#!/bin/bash
B=/home/helio_coelho/stadiumPS4/ps4-game-build
cd $B
echo "== ps4_game wrap-related symbols (no demangle)"
llvm-nm-18 ps4_game | grep -E ' (U|T|t|W|w) (__wrap_|__real_|pthread_create$|pthread_once$|scePthreadSetaffinity|scePthreadGetaffinity|scePthreadSetprio|__cxa_guard)'
echo "== U refs to __cxa_guard* in linked ps4_game:"
llvm-nm-18 ps4_game | grep -cE ' U __cxa_guard'
echo "== U refs to pthread_once/pthread_create in linked ps4_game:"
llvm-nm-18 ps4_game | grep -E ' U pthread_(once|create)$'
echo "== objects with U __cxa_guard* (per TU):"
find . -name '*.o' -print0 | while IFS= read -r -d '' f; do
  n=$(llvm-nm-18 "$f" 2>/dev/null | grep -cE ' U __cxa_guard')
  if [ "$n" != "0" ]; then echo "$f guard_U=$n"; fi
done
echo "== objects with U pthread_once / pthread_create:"
find . -name '*.o' -print0 | while IFS= read -r -d '' f; do
  n=$(llvm-nm-18 "$f" 2>/dev/null | grep -cE ' U pthread_(once|create)$')
  if [ "$n" != "0" ]; then echo "$f refs=$n"; fi
done
echo "== ps4_thread_wrap object"
find . -name 'ps4_thread_wrap*.o' -exec ls -la --time-style=full-iso {} \;
echo "== source mtimes"
ls -la --time-style=full-iso /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_game/ps4_thread_wrap.cpp /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_game/CMakeLists.txt /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/lib/N64ModernRuntime/ultramodern/src/threads.cpp /home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/lib/N64ModernRuntime/librecomp/src/recomp.cpp
