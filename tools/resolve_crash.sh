#!/bin/bash
# Resolve the PS4 crash-handler backtrace (tools/resolve_crash.sh).
#
# The game's crash handler (ps4_game/main_ps4.cpp) writes lines like:
#     === CRASH: anchor=0x0000000000001234 frames=17 ===
#     === CRASH: frame[00]=0x0000000000abcdef ===
# to /data/gate_log.txt (and stderr). The frame addresses are RUNTIME addresses.
# This script computes the module load base from the anchor
# (anchor_runtime - anchor_link, where anchor = &crash_handler) and maps each
# frame onto the nearest preceding symbol in the unstripped ELF.
#
# Usage:
#   tools/resolve_crash.sh <crash-log-file> [elf]
#   (elf defaults to the last build at /tmp/ps4-game-build/ps4_game)
#
# ASCII only; run under WSL bash.
set -euo pipefail

LOG="${1:?usage: resolve_crash.sh <crash-log-file> [elf]}"
ELF="${2:-/tmp/ps4-game-build/ps4_game}"

if [[ ! -f "$LOG" ]]; then echo "!! log not found: $LOG" >&2; exit 1; fi
if [[ ! -f "$ELF" ]]; then echo "!! elf not found: $ELF" >&2; exit 1; fi

ANCHOR_RUNTIME=$(grep -m1 -oE 'anchor=0x[0-9a-fA-F]+' "$LOG" | cut -d= -f2 || true)
if [[ -z "$ANCHOR_RUNTIME" ]]; then
    echo "!! no 'anchor=' line in $LOG" >&2
    exit 1
fi

ANCHOR_LINK=$(nm "$ELF" | awk '$3=="crash_handler"{print $1; exit}')
if [[ -z "$ANCHOR_LINK" ]]; then
    echo "!! symbol 'crash_handler' not found in $ELF (is it the unstripped ELF?)" >&2
    exit 1
fi

BASE=$(( 0x$ANCHOR_RUNTIME - 0x$ANCHOR_LINK ))
printf 'anchor runtime 0x%s  link 0x%s  ->  module base 0x%X\n\n' \
    "$ANCHOR_RUNTIME" "$ANCHOR_LINK" "$BASE"

# Symbol table sorted by address, for nearest-preceding lookup.
nm -n --defined-only "$ELF" 2>/dev/null | awk 'NF>=3{print strtonum("0x"$1)" "$3}' > /tmp/psr_symbols_sorted.txt

resolve() { # $1 = runtime address
    local rel=$(( $1 - BASE ))
    local hit
    hit=$(awk -v a="$rel" '$1<=a{s=$0} END{print s}' /tmp/psr_symbols_sorted.txt)
    if [[ -n "$hit" ]]; then
        local symaddr=${hit%% *}
        local sym=${hit#* }
        printf '    0x%016x -> 0x%08x  %s+0x%x' "$1" "$rel" "$sym" $(( rel - symaddr ))
    else
        printf '    0x%016x -> 0x%08x  ??' "$1" "$rel"
    fi
}

n=0
while IFS= read -r line; do
    addr=$(printf '%s' "$line" | grep -oE 'frame\[[0-9]+\]=0x[0-9a-fA-F]+' | cut -d= -f2 || true)
    [[ -z "$addr" ]] && continue
    resolve $(( 0x$addr ))
    printf '   (raw %s)\n' "$addr"
    n=$((n+1))
done < <(grep -E 'frame\[' "$LOG")

if [[ $n -eq 0 ]]; then echo "!! no frame lines found in $LOG" >&2; exit 1; fi
