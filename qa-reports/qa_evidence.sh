#!/bin/bash
# QA evidence collection (read-only).
P=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
L=$P/logs/console/gate_log_20261129_135855.txt
echo "== resolver output: save/boot-path symbols"
grep -ciE 'read_save_file|init_saving|create_directories|wait_for_game|recomp::start|saving' /tmp/qa_resolve_tests/pinned_elf_main.out
echo "== resolver output: any _ZN symbol of librecomp/ultramodern in the dump"
grep -cE '_ZN(8recomp|10ultramodern)' /tmp/qa_resolve_tests/pinned_elf_main.out
echo "== crash log: full non-stk header lines"
grep -vE 'stk\[' "$L" | head -40
echo "== log file timestamps"
ls -l --time-style=+%Y-%m-%d_%H:%M:%S "$P"/logs/console/gate_log_20261129_13*.txt
echo "== commit dates (runtime cdf13be vs crash log name)"
git -C "$P/lib/N64ModernRuntime" log -1 --format='%H %ci' cdf13be
git -C "$P" log -1 --format='%H %ci' dcf56e4
echo "== symbols containing 'init_saving' in pinned ELF"
nm -C /home/helio_coelho/stadiumPS4/ps4-game-build/ps4_game.a194b8c | grep -E 'init_saving|read_save_file' | head -5
echo "== callers of read_save_file/init_saving in the ELF (rough: is there a text ref?)"
nm -C /home/helio_coelho/stadiumPS4/ps4-game-build/ps4_game.a194b8c | grep -E 'wait_for_game_started' | head -3
