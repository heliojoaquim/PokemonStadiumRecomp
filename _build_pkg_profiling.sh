#!/usr/bin/env bash
# _build_pkg_profiling.sh — PKG com o eboot de profiling (Conker-style perf log).
#
# Baseado em _build_pkg_with_rom.sh + package_with_rom.sh, com a correção do
# "No usable version of libssl was found": o PkgTool.Core (linux) carrega
# libssl dinamicamente apenas na etapa de assinatura (pkg_build), então toda
# a execução usa LD_LIBRARY_PATH apontando para o cache openssl11 do projeto.
# Tudo roda com os binários linux do toolchain (sem dotnet/windows dll).
set -euo pipefail

export DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
export DOTNET_ROLL_FORWARD=Major
export LD_LIBRARY_PATH="/home/helio_coelho/.cache/orbis-ports/openssl11/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

TC=/home/helio_coelho/.local/opt/openorbis-ps4-toolchain-v0.5.4
STAGE=/tmp/pkgbuild-prof/PS4_PKG
OUT=/tmp/pkgbuild-prof/pkg-output
REPO=/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp
EBOOT=/home/helio_coelho/stadiumPS4/ps4-game-build/eboot.bin
PKG_TOOL="$TC/bin/linux/PkgTool.Core"

echo "=== Building PKG: eboot com profiling + ROM ==="
ls -la "$EBOOT"

rm -rf /tmp/pkgbuild-prof
mkdir -p "$STAGE/sce_sys" "$STAGE/sce_module" "$OUT"

cp "$EBOOT" "$STAGE/eboot.bin"
cp "$REPO/baserom.z64" "$STAGE/baserom.z64"
cp "$TC/samples/hello_world/sce_module/libc.prx" "$STAGE/sce_module/"
cp "$TC/samples/hello_world/sce_module/libSceFios2.prx" "$STAGE/sce_module/"
# icon0: cover art downscaled to the PS4 spec (512x512 PNG32) via ImageMagick
# (ps4_game/assets/icon0.png; regenerate with tools/make_icon0.sh). Fallback to
# the generator if the asset is missing.
ICON_ASSET="$REPO/ps4_game/assets/icon0.png"
if [ -f "$ICON_ASSET" ]; then
    cp "$ICON_ASSET" "$STAGE/sce_sys/icon0.png"
else
    python3 "$REPO/ps4_test/make_icon.py" "$STAGE/sce_sys/icon0.png"
fi

# App identity: no more BREW00083/HELLOWORLD placeholders. PKMN00001 installs
# as its own entry ("Pokemon Stadium", v1.00); the old BREW00083 install stays
# on the console until it is uninstalled manually.
CONTENT_ID="IV0000-PKMN00001_00-POKESTADIUM00000"

echo "--- param.sfo ---"
"$PKG_TOOL" sfo_new "$STAGE/sce_sys/param.sfo"
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" APP_TYPE --type Integer --maxsize 4 --value 1
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" APP_VER --type Utf8 --maxsize 8 --value 1.00
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" ATTRIBUTE --type Integer --maxsize 4 --value 0
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" CATEGORY --type Utf8 --maxsize 4 --value gd
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" CONTENT_ID --type Utf8 --maxsize 48 --value "$CONTENT_ID"
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" DOWNLOAD_DATA_SIZE --type Integer --maxsize 4 --value 0
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" SYSTEM_VER --type Integer --maxsize 4 --value 0
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" TITLE --type Utf8 --maxsize 128 --value "Pokemon Stadium"
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" TITLE_ID --type Utf8 --maxsize 12 --value PKMN00001
"$PKG_TOOL" sfo_setentry "$STAGE/sce_sys/param.sfo" VERSION --type Utf8 --maxsize 8 --value 1.00

echo "--- GP4 ---"
cd "$STAGE"
rm -f PS4_TOOLCHAIN_TEST.gp4
"$TC/bin/linux/create-gp4" \
    -out PS4_TOOLCHAIN_TEST.gp4 \
    --content-id="$CONTENT_ID" \
    --files "eboot.bin sce_sys/param.sfo sce_sys/icon0.png sce_module/libc.prx sce_module/libSceFios2.prx baserom.z64"

echo "--- PKG build ---"
"$PKG_TOOL" pkg_build "$STAGE/PS4_TOOLCHAIN_TEST.gp4" "$OUT"

echo "--- Validate ---"
"$PKG_TOOL" pkg_validate --verbose "$OUT/$CONTENT_ID.pkg" | tail -3

cp "$OUT/$CONTENT_ID.pkg" "$REPO/output/PokeStadium_FPSFix.pkg"
echo "=== PKG com profiling copiado para output/PokeStadium_FPSFix.pkg ==="
ls -la "$REPO/output/PokeStadium_FPSFix.pkg"
sha256sum "$REPO/output/PokeStadium_FPSFix.pkg"
