#!/bin/bash
# Resolve the PS4 crash-handler diagnostics (tools/resolve_crash.sh).
#
# The game's crash handler (ps4_game/main_ps4.cpp) writes to /data/gate_log.txt:
#     === CRASH: anchor=0x... rip=... rsp=... ===     (module base = anchor - link(crash_handler))
#     === CRASH: frame[NN]=0x... ===                  (unwinder frames; often only the handler itself)
#     === CRASH: stk[NNN]=0x... ===                   (256 raw stack words from rsp)
#
# The module loads at a per-run base (ASLR); the anchor gives it exactly.
# Frames/stack words are RUNTIME addresses; this script subtracts the base and
# maps each word that lands inside a text symbol onto the nearest preceding
# symbol in the unstripped ELF.
#
# Usage:
#   tools/resolve_crash.sh <crash-log-file> [elf]
#   (elf defaults to the persistent build at ~/stadiumPS4/ps4-game-build/ps4_game)
#
# ASCII only; run under WSL bash.
set -euo pipefail

LOG="${1:?usage: resolve_crash.sh <crash-log-file> [elf]}"
ELF="${2:-/home/helio_coelho/stadiumPS4/ps4-game-build/ps4_game}"

if [[ ! -f "$LOG" ]]; then echo "!! log not found: $LOG" >&2; exit 1; fi
if [[ ! -f "$ELF" ]]; then echo "!! elf not found: $ELF" >&2; exit 1; fi

ANCHOR_RUNTIME=$(grep -m1 -oE 'anchor=0x[0-9a-fA-F]+' "$LOG" | cut -d= -f2 || true)
if [[ -z "$ANCHOR_RUNTIME" ]]; then
    echo "!! no 'anchor=' line in $LOG" >&2
    exit 1
fi

ANCHOR_LINK=$(nm "$ELF" | awk '$3=="_ZL13crash_handleriP9__siginfoPv"{print $1; exit}')
if [[ -z "$ANCHOR_LINK" ]]; then
    echo "!! mangled 'crash_handler' symbol not found in $ELF" >&2
    exit 1
fi

BASE=$(( 0x$ANCHOR_RUNTIME - 0x$ANCHOR_LINK ))
printf 'anchor runtime 0x%s  link 0x%s  ->  module base 0x%X\n\n' \
    "$ANCHOR_RUNTIME" "$ANCHOR_LINK" "$BASE"

# Symbol table sorted by address, for nearest-preceding lookup.
nm -n --defined-only "$ELF" 2>/dev/null | awk 'NF>=3{print strtonum("0x"$1)" "$3}' > /tmp/psr_symbols_sorted.txt

resolve_one() { # $1 = runtime address -> prints "sym+off" or nothing
    local rel=$(( $1 - BASE ))
    local hit
    hit=$(awk -v a="$rel" '$1<=a{s=$0} END{print s}' /tmp/psr_symbols_sorted.txt)
    if [[ -z "$hit" ]]; then return; fi
    local symaddr=${hit%% *}
    local sym=${hit#* }
    # Skip file/section markers when a real symbol is below
    printf '%s+0x%x' "$sym" $(( rel - symaddr ))
}

echo "=== unwinder frames ==="
grep -oE 'frame\[[0-9]+\]=0x[0-9a-fA-F]+' "$LOG" | cut -d= -f2 | while read -r a; do
    [[ -z "$a" ]] && continue
    printf '  frame 0x%s -> %s\n' "$a" "$(resolve_one $(( 0x$a )) || true)"
done

echo
echo "=== stack words inside the module (return-address candidates) ==="
grep -oE 'stk\[[0-9]+\]=0x[0-9a-fA-F]+' "$LOG" | cut -d= -f2 | while read -r a; do
    [[ -z "$a" ]] && continue
    v=$(( 0x$a ))
    rel=$(( v - BASE ))
    if [[ $rel -lt 0 || $rel -ge 0x10000000 ]]; then continue; fi
    sym=$(resolve_one "$v" || true)
    [[ -z "$sym" ]] && continue
    # plausibility: only code-like offsets (nearest symbol within 64 KiB)
    off=${sym##*+0x}
    sym=${sym%+0x*}
    if [[ ${#off} -gt 0 ]] 2>/dev/null && (( 16#$off < 0x10000 )); then
        printf '  stk 0x%016x -> %s+0x%s\n' "$v" "$sym" "$off"
    fi
done | awk '!seen[$0]++' | head -40
