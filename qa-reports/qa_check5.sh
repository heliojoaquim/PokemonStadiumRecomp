#!/bin/bash
B=/home/helio_coelho/stadiumPS4/ps4-game-build
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
OUT=$R/qa-reports/tmp_build
cd $B
[ -f $OUT/cmds.txt ] || ninja -t commands ps4_game > $OUT/cmds.txt 2>/dev/null
for src in lib/N64ModernRuntime/ultramodern/src/threads.cpp lib/N64ModernRuntime/librecomp/src/recomp.cpp; do
  cmd=$(grep -F " -c $R/$src" $OUT/cmds.txt | head -1)
  name=$(basename $src)
  echo "-- $src : cmd found: $([ -n "$cmd" ] && echo yes || echo no)"
  [ -z "$cmd" ] && continue
  cmd2=$(echo "$cmd" | sed -E 's# -o [^ ]+# -o '"$OUT"'/check_'"$name"'.obj#; s# -MD -MT [^ ]+ -MF [^ ]+##; s#-MF [^ ]+##')
  eval "$cmd2 -Wall -Wextra" > $OUT/warn_$name.txt 2>&1
  echo "   exit=$? warnings=$(grep -c 'warning:' $OUT/warn_$name.txt) errors=$(grep -c 'error:' $OUT/warn_$name.txt)"
  grep -E 'warning:|error:' $OUT/warn_$name.txt | grep -E 'threads.cpp|recomp.cpp|ps4_trace' | head -10
done
echo "== desktop-side syntax: ps4_trace.hpp non-ORBIS build"
printf '#include "ultramodern/ps4_trace.hpp"\nint main(){psr_trace("x %%d",1);psr_trace_now("y");return 0;}\n' > $OUT/desk_trace.cpp
g++ -std=c++20 -Wall -Wextra -fsyntax-only -I$R/lib/N64ModernRuntime/ultramodern/include $OUT/desk_trace.cpp && echo "   desktop no-op header OK"
