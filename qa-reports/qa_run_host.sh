#!/bin/bash
R=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
H=$R/qa-reports/tmp_build/host
INC="-I$R/lib/N64ModernRuntime/ultramodern/include"
CXX=${CXX:-g++}
cd $H
echo "compiler: $($CXX --version | head -1)"
WRAPS="-Wl,--wrap=pthread_create -Wl,--wrap=pthread_once"
echo "### build A (default, -Wall -Wextra)"
$CXX -std=c++20 -O1 -g -Wall -Wextra $INC wrap_test.cpp $WRAPS -pthread -o test_A 2> buildA.txt; echo "build A exit=$? warnings=$(grep -c warning: buildA.txt)"
grep -E 'warning|error' buildA.txt | grep -v 'wrap_test.cpp' | head -5
echo "### run A (pin on)"
./test_A 2>&1; echo "exit=$?"
echo "### run A (PSR_THREAD_PIN=0)"
PSR_THREAD_PIN=0 ./test_A 2>&1; echo "exit=$?"
echo "### build B (ASan+UBSan+LSan)"
$CXX -std=c++20 -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=undefined $INC wrap_test.cpp $WRAPS -pthread -o test_B 2> buildB.txt; echo "build B exit=$?"
./test_B 2>&1 | tail -40; echo "exit=$?"
echo "### build C (malloc-failure path)"
$CXX -std=c++20 -O1 -g -DQA_MALLOC_TEST $INC wrap_test.cpp $WRAPS -Wl,--wrap=malloc -pthread -o test_C 2> buildC.txt; echo "build C exit=$?"
./test_C 2>&1; echo "exit=$?"
