#!/usr/bin/env bash
# Run on Ubuntu 24.04 with love, patchelf and wrappe installed.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 tools/package_game.py
root=$PWD
arch=$(dpkg --print-architecture)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

mkdir -p Bloomcraft/{lib,licenses}
cp /usr/bin/love-11.5 Bloomcraft/bloomcraft
cp /usr/share/doc/love/copyright Bloomcraft/licenses/love.txt
ldd Bloomcraft/bloomcraft > dependencies
if grep -F 'not found' dependencies; then exit 1; fi
while read -r name arrow path _; do
    [[ $arrow == '=>' && $path == /* ]] || continue
    real=$(realpath "$path")
    owner=$(dpkg-query -S "$real" 2>/dev/null || dpkg-query -S "${real#/usr}" 2>/dev/null || dpkg-query -S "$path")
    package=${owner%%:*}
    # Keep the host's dynamic loader and matching glibc together.
    [[ $package != libc6 ]] || continue
    cp "$real" "Bloomcraft/lib/$name"
    cp "/usr/share/doc/$package/copyright" "Bloomcraft/licenses/$package.txt"
done < dependencies
patchelf --force-rpath --set-rpath '$ORIGIN/lib' Bloomcraft/bloomcraft
cat "$root/dist/Bloomcraft.love" >> Bloomcraft/bloomcraft
"${WRAPPE:-wrappe}" --compression 19 --unpack-target temp --unpack-directory Bloomcraft-runtime \
    --show-information none Bloomcraft Bloomcraft/bloomcraft "$root/dist/Bloomcraft-Linux-$arch"
