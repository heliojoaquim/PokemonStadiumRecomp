#!/bin/bash
# QA test harness (read-only against production; writes only under /tmp and qa-reports/).
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/tools/resolve_crash.sh
L=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/logs/console/gate_log_20261129_135855.txt
E=/home/helio_coelho/stadiumPS4/ps4-game-build/ps4_game.a194b8c
T=/tmp/qa_resolve_tests
mkdir -p "$T"
: > "$T/empty.txt"
grep -v 'CRASH: anchor=' "$L" > "$T/noanchor.txt"

run() {  # name, args...
    local name="$1"; shift
    bash "$R" "$@" > "$T/$name.out" 2> "$T/$name.err"
    local rc=$?
    echo "=== $name  rc=$rc  stdout_lines=$(wc -l < "$T/$name.out")  stderr=$(head -c 200 "$T/$name.err" | tr -d '\n')"
}

run nonexistent_log   "$T/does_not_exist.txt" "$E"
run empty_log         "$T/empty.txt" "$E"
run no_anchor_log     "$T/noanchor.txt" "$E"
run no_args
run missing_elf       "$L" "$T/nope.elf"
run pinned_elf_main   "$L" "$E"
run default_elf       "$L"

echo "=== leftover psr-resolve temp dirs: $(ls -d /tmp/psr-resolve.* 2>/dev/null | wc -l)"
echo "=== pinned-run first 4 lines:"
head -4 "$T/pinned_elf_main.out"
echo "=== default-elf warnings:"
grep -c 'WARNING' "$T/default_elf.out"
