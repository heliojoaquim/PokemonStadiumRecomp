#!/bin/bash
D=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/qa-reports
which g++ || { echo "g++ missing"; exit 2; }
g++ -std=c++17 -Wall -Wextra -o /tmp/qa_fs_semantics "$D/qa_fs_semantics.cpp" && /tmp/qa_fs_semantics
echo "rc=$?"
