#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# build.sh <kernel tree> <wireguard-linux-compat checkout> [debug]
# Builds wireguard.ko for the GL-BE3600. The kernel tree is QSDK 12.5 linux-5.4,
# configured with the router's own /proc/config.gz (see README). "debug" builds
# the module that runs the self-tests when loaded; do not benchmark that one.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); k=$(realpath "$1"); src=$(realpath "$2")
out=${OUT:-$PWD/be3600-build}; rm -rf "$out"; mkdir -p "$out"
git -C "$src" archive 18fbcd6 src | tar -x -C "$out"
patch -s -p1 -d "$out" < "$here/be3600.patch"
opt=(); [ "${3:-}" = debug ] && opt=(CONFIG_WIREGUARD_DEBUG=y)
make -s -C "$k" M="$out/src" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
	CC="${CC:-aarch64-linux-gnu-gcc-12}" EXTRA_CFLAGS="-Wno-stringop-overread" \
	"${opt[@]}" -j"$(nproc)" modules
aarch64-linux-gnu-strip -g -o "$out/wireguard.ko" "$out/src/wireguard.ko"
readelf -p .modinfo "$out/wireguard.ko" | grep vermagic
echo "$out/wireguard.ko"
