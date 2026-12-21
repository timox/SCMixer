#!/bin/bash
# Paquet d’essai Debian 13 pour la session PipeWire de l’utilisateur.
set -euo pipefail
umask 022
if [[ -n ${3:-} && ! $3 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Version attendue au format X.Y.Z" >&2
    exit 1
fi
version=${3:-0.1.0~pipewire1}
repo=$(cd "$(dirname "$0")/../.." && pwd)
build=${1:-"$repo/desktop/build/linux"}
out=${2:-"$build"}
mkdir -p "$build" "$out"
cmake -S "$repo/desktop" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_SKIP_RPATH=ON -DQT_QML_NO_CACHEGEN=ON
cmake --build "$build" --target scmixer --parallel "${JOBS:-3}"
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
app="$stage/usr/lib/scmixer"
mkdir -p "$app/engine" "$stage/DEBIAN" "$stage/usr/share/applications"
install -m 755 -s "$build/scmixer" "$app/scmixer"
install -Dm755 "$repo/installer/linux/scmixer" "$stage/usr/bin/scmixer"
install -m644 "$repo/installer/linux/launch.mjs" "$app/"
install -Dm644 "$repo/desktop/resources/scmixer-256.png" "$stage/usr/share/icons/hicolor/256x256/apps/scmixer.png"
install -Dm644 "$repo/desktop/resources/fonts/OFL.txt" "$stage/usr/share/doc/scmixer/OFL.txt"
install -Dm644 "$repo/installer/linux/README.md" "$stage/usr/share/doc/scmixer/README.md"
cp -R "$repo/engine"/{src,sc,openapi.yaml,package.json,package-lock.json} "$app/engine/"
find "$app/engine/sc" -name '*.scx' -delete
(cd "$app/engine" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund)
cat >"$stage/usr/share/applications/scmixer.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=SCMixer
Exec=scmixer
Icon=scmixer
Categories=AudioVideo;Audio;Mixer;
Terminal=false
DESKTOP
arch=$(dpkg --print-architecture)
cat >"$stage/DEBIAN/control" <<CONTROL
Package: scmixer
Version: $version
Architecture: $arch
Maintainer: SCMixer <noreply@users.noreply.github.com>
Section: sound
Priority: optional
Depends: libc6 (>= 2.38), libstdc++6 (>= 14), libgcc-s1, nodejs (>= 20.19), supercollider-language (>= 3.13), supercollider-server, pipewire-bin, pipewire-jack, libqt6core6t64 (>= 6.8), libqt6gui6, libqt6widgets6, libqt6network6, libqt6qml6, libqt6quick6, libqt6quickcontrols2-6, libqt6websockets6, qt6-qpa-plugins, qml6-module-qtcore, qml6-module-qtqml, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-dialogs, qml6-module-qtquick-layouts, qml6-module-qtquick-shapes, qml6-module-qtquick-templates, qml6-module-qtquick-window
Recommends: qt6-wayland, qpwgraph
Description: SCMixer pour PipeWire (version expérimentale)
 Interface Qt et moteur SuperCollider avec ports JACK sous PipeWire.
CONTROL
chmod -R u+rwX,go+rX "$stage"
chmod 755 "$stage" "$stage/DEBIAN"
dpkg-deb --root-owner-group -Zxz -z4 --build "$stage" "$out/SCMixer-${version}-Linux-${arch}.deb"
