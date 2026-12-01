#!/bin/bash
# QA build check. Build output goes to the existing ps4-game-build directory (not production source).
set -u
SRC=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_game
BLD=/home/helio_coelho/stadiumPS4/ps4-game-build
TC=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/ps4_test/ps4-rt64-toolchain.cmake
LOG=/tmp/qa_build.log
echo "== toolchain file exists: $(test -f "$TC" && echo yes || echo NO)"
echo "== tools: cmake=$(command -v cmake) ninja=$(command -v ninja)"
echo "== sha256 eboot BEFORE:"; sha256sum "$BLD/eboot.bin"
echo "== ninja dry-run (what would rebuild):"
ninja -C "$BLD" -n ps4_game 2>&1 | tail -3
echo "== configure:"
cmake -S "$SRC" -B "$BLD" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$TC" -DCMAKE_BUILD_TYPE=Release > "$LOG" 2>&1
echo "configure rc=$?"
echo "== build:"
ninja -C "$BLD" -j8 ps4_game >> "$LOG" 2>&1
echo "build rc=$?"
echo "== last lines:"
tail -4 "$LOG"
echo "== warnings in build log: $(grep -ci 'warning' "$LOG")  errors: $(grep -ci ' error' "$LOG")"
echo "== sha256 eboot AFTER:"; sha256sum "$BLD/eboot.bin"
echo "== expected: e6230acdf03f9a3d0df0b877d4b6215e74084f20933fa480b8af6364eed4cf7c"
