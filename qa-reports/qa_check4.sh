#!/bin/bash
B=/home/helio_coelho/stadiumPS4/ps4-game-build
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
OUT=$R/qa-reports/tmp_build
mkdir -p $OUT
cd $B
objdump -d --no-show-raw-insn ps4_game > $OUT/psr_disasm.txt 2>$OUT/objdump.err
echo "disasm lines: $(wc -l < $OUT/psr_disasm.txt)"
echo "== PLT-level raw refs"
echo "pthread_once@plt calls: $(grep -c 'call.*pthread_once@plt' $OUT/psr_disasm.txt)"
echo "pthread_create@plt calls: $(grep -c 'call.*pthread_create@plt' $OUT/psr_disasm.txt)"
echo "== recompile changed TUs with warnings (same flags as ninja, output to qa-reports/tmp_build)"
ninja -t commands ps4_game > $OUT/cmds.txt 2>/dev/null
for src in ps4_game/ps4_thread_wrap.cpp; do
  cmd=$(grep -F " -c $R/$src" $OUT/cmds.txt | head -1)
  if [ -z "$cmd" ]; then cmd=$(grep -F "$src" $OUT/cmds.txt | grep -- ' -c ' | head -1); fi
  echo "-- $src : cmd found: $([ -n "$cmd" ] && echo yes || echo no)"
  [ -z "$cmd" ] && continue
  # redirect the output object and the depfile to the temp dir; keep warnings
  cmd2=$(echo "$cmd" | sed -E 's# -o [^ ]+# -o '"$OUT"'/check.obj#; s# -MD -MT [^ ]+ -MF [^ ]+##; s#-MF [^ ]+##')
  cd $B
  eval "$cmd2 -Wall -Wextra" > $OUT/warn_$(basename $src).txt 2>&1
  echo "   exit=$? warnings=$(grep -c 'warning:' $OUT/warn_$(basename $src).txt) errors=$(grep -c 'error:' $OUT/warn_$(basename $src).txt)"
  grep -E 'warning:|error:' $OUT/warn_$(basename $src).txt | head -20
done
for src in N64ModernRuntime/ultramodern/src/threads.cpp; do
  :
done
echo "== done"
