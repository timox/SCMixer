#!/usr/bin/env bash
# Build the isolated Linux VST3 host with the same extension version as Windows.
set -euo pipefail
work=$(realpath -m "$1")
dest=$(realpath -m "$2")
mkdir -p "$work" "$dest"
cd "$work"
checkout() {
    local repo=$1 dir=$2 revision=$3
    if [[ ! -d $dir/.git ]]; then git init -q "$dir"; fi
    if ! git -C "$dir" cat-file -e "$revision^{commit}" 2>/dev/null; then
        git -C "$dir" fetch --no-tags --depth=1 "https://github.com/$repo.git" "$revision"
    fi
    git -C "$dir" checkout -q --detach "$revision"
    git -C "$dir" diff --exit-code HEAD
}
checkout Spacechild1/vstplugin vstplugin d83c171a6cb37cfb7835f7aa50e1fc2920e05bfa
checkout steinbergmedia/vst3_pluginterfaces sdk/pluginterfaces 31d6eeba6daaa3e2a8bfbe3e7a90ca0b7fbfbc1c
checkout supercollider/supercollider sc 426edf6d8742e1cc3bd85b51ca0c4e595d37a903
cmake -G Ninja -S vstplugin -B build -DCMAKE_BUILD_TYPE=Release -DSC_INSTALLDIR="$dest" \
    -DSC_INCLUDEDIR="$work/sc" -DVST3DIR="$work/sdk" -DPD=OFF -DVST2=OFF -DWINE=OFF -DTESTSUITE=OFF
cmake --build build --parallel "${JOBS:-3}" --target install
install -m644 sdk/pluginterfaces/LICENSE.txt "$dest/VSTPlugin/Steinberg.txt"
install -m644 sc/COPYING "$dest/VSTPlugin/SuperCollider.txt"
test -x "$dest/VSTPlugin/plugins/host"
test -f "$dest/VSTPlugin/plugins/VSTPlugin.so"
