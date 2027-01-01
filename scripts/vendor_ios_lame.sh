#!/usr/bin/env bash
# Populates ios/Packages/Sources/CLame/lame/ from the vendored LAME 3.100 tree
# (running scripts/vendor_lame.sh first if core/audio/src/main/cpp/lame/ is absent).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_LAME="${REPO_ROOT}/core/audio/src/main/cpp/lame"
IOS_LAME="${REPO_ROOT}/ios/Packages/Sources/CLame/lame"

if [[ ! -f "${ANDROID_LAME}/libmp3lame/lame.c" ]]; then
    echo "vendor-ios-lame: Android LAME directory not found; running scripts/vendor_lame.sh"
    bash "${REPO_ROOT}/scripts/vendor_lame.sh"
fi

rm -rf "${IOS_LAME}"
mkdir -p "${IOS_LAME}/include" "${IOS_LAME}/libmp3lame" "${IOS_LAME}/mpglib"

cp "${ANDROID_LAME}/config.h" "${IOS_LAME}/config.h"
cp -R "${ANDROID_LAME}/include/." "${IOS_LAME}/include/"
cp -R "${ANDROID_LAME}/libmp3lame/." "${IOS_LAME}/libmp3lame/"
cp -R "${ANDROID_LAME}/mpglib/." "${IOS_LAME}/mpglib/"

echo "vendor-ios-lame: done — $(find "${IOS_LAME}/libmp3lame" -maxdepth 1 -name '*.c' | wc -l) top-level libmp3lame sources in ${IOS_LAME}"
