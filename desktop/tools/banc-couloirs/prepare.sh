#!/bin/sh
# Prépare les modules QML du banc : SCMixer.Theme et SCMixer.Style pointent sur les fichiers du dépôt.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
THEME="$HERE/../../qml/theme"
mkdir -p "$HERE/imports/SCMixer/Theme" "$HERE/imports/SCMixer/Style"
for f in Theme.qml ValueFormat.js ThemeCanvas.qml; do ln -sf "$THEME/$f" "$HERE/imports/SCMixer/Theme/$f"; done
printf 'module SCMixer.Theme\nsingleton Theme 1.0 Theme.qml\nThemeCanvas 1.0 ThemeCanvas.qml\n' > "$HERE/imports/SCMixer/Theme/qmldir"
echo "module SCMixer.Style" > "$HERE/imports/SCMixer/Style/qmldir"
for f in "$THEME"/SCMixer/*.qml; do n=$(basename "$f" .qml); ln -sf "$f" "$HERE/imports/SCMixer/Style/$n.qml"; echo "$n 1.0 $n.qml" >> "$HERE/imports/SCMixer/Style/qmldir"; done
