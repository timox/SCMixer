#!/bin/bash
# Paquet d’essai pour la session PipeWire de l’utilisateur, construit avec la Qt de la distribution qui l’exécute.
# La CI construit un paquet par distribution (Debian 13, Ubuntu 26.04) et le vérifie dans une image propre de la même
# distribution (installer/linux/verifier-installation.sh). Le nom du fichier porte la version et la distribution cible.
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
shlib=$(mktemp -d)
trap 'rm -rf -- "$stage" "$shlib"' EXIT
app="$stage/usr/lib/scmixer"
mkdir -p "$app/engine" "$stage/DEBIAN" "$stage/usr/share/applications"
install -m 755 -s "$build/scmixer" "$app/scmixer"
install -Dm755 "$repo/installer/linux/scmixer" "$stage/usr/bin/scmixer"
install -m644 "$repo/installer/linux/launch.mjs" "$app/"
install -Dm644 "$repo/desktop/resources/scmixer-256.png" "$stage/usr/share/icons/hicolor/256x256/apps/scmixer.png"
install -Dm644 "$repo/desktop/resources/fonts/OFL.txt" "$stage/usr/share/doc/scmixer/OFL.txt"
install -Dm644 "$repo/installer/linux/README.md" "$stage/usr/share/doc/scmixer/README.md"
cp -R "$repo/engine"/{src,sc,faust,openapi.yaml,package.json,package-lock.json} "$app/engine/"
bash "$repo/installer/linux/build-vst.sh" "$build/vst-host" "$app/engine/vendor"
(cd "$repo/engine" && npm ci --omit=dev --ignore-scripts --no-audit --no-fund)
python3 "$repo/installer/build-audition.py" "$build/vst-host/sc/include" "$app/engine/sc/plugins" "$build/audition"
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
# Bibliothèques liées à l’exécutable : dpkg-shlibdeps lit ses NEEDED et les fichiers symbols de la distribution
# (seuils de version exacts, aucun oubli). Il n’accepte de travailler que depuis un dossier qui contient debian/control.
mkdir "$shlib/debian"
printf 'Source: scmixer\n\nPackage: scmixer\nArchitecture: any\n' >"$shlib/debian/control"
libs=$(cd "$shlib" && dpkg-shlibdeps -O -e"$app/scmixer" -e"$app/engine/vendor/VSTPlugin/plugins/host" -e"$app/engine/vendor/VSTPlugin/plugins/VSTPlugin.so")
libs=${libs#shlibs:Depends=}
if [[ $libs != *libqt6quick6* ]]; then
    echo "dpkg-shlibdeps n’a pas trouvé les bibliothèques Qt : $libs" >&2
    exit 1
fi
# Hors ELF, à déclarer à la main :
# - modules QML importés par desktop/qml (QtCore, QtQml, QtQuick, Controls, Dialogs, Layouts, Shapes) et plugins de
#   plateforme Qt, chargés à l’exécution ;
# - nodejs >= 20.10 pour les attributs d’import « with { type: 'json' } » du moteur (Node 18 les refuse) ;
# - SuperCollider et la couche JACK de PipeWire, lancés par le moteur et par usr/bin/scmixer (pw-jack).
qml='qml6-module-qtcore, qml6-module-qtqml, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-dialogs, qml6-module-qtquick-layouts, qml6-module-qtquick-shapes, qml6-module-qtquick-templates, qml6-module-qtquick-window'
size=$(du -sk --exclude=DEBIAN "$stage" | cut -f1)
cat >"$stage/DEBIAN/control" <<CONTROL
Package: scmixer
Version: $version
Architecture: $arch
Maintainer: SCMixer <noreply@users.noreply.github.com>
Section: sound
Priority: optional
Installed-Size: $size
Depends: $libs, qt6-qpa-plugins, $qml, nodejs (>= 20.10), supercollider-language (>= 3.13), supercollider-server, pipewire-bin, pipewire-jack
Recommends: qt6-wayland, qpwgraph, timox-sc-probe, timox-sc-analyzer, timox-sc-fx-direct
Description: SCMixer pour PipeWire (version expérimentale)
 Interface Qt et moteur SuperCollider avec ports JACK sous PipeWire.
CONTROL
chmod -R u+rwX,go+rX "$stage"
chmod 755 "$stage" "$stage/DEBIAN"
# Distribution cible lue dans os-release : debian13, ubuntu26.04…
distribution=$(. /etc/os-release && echo "${ID}${VERSION_ID}")
dpkg-deb --root-owner-group -Zxz -z4 --build "$stage" "$out/SCMixer-${version}-${distribution}-${arch}.deb"
