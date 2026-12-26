#!/bin/bash
# Vérifie le paquet dans un conteneur Debian ou Ubuntu propre, comme le ferait un utilisateur :
# installation par APT (dépendances résolues par la distribution), chargement de la fenêtre sans écran,
# puis lancement complet (interface + moteur) sous PipeWire, démarrage de scsynth par l’API et arrêt.
# Usage (root, conteneur jetable) : installer/linux/verifier-installation.sh ./SCMixer-X.Y.Z-debian13-amd64.deb
set -euo pipefail
deb=$(readlink -f "$1")
export DEBIAN_FRONTEND=noninteractive
. /etc/os-release
echo "== $PRETTY_NAME"
apt-get update -q
apt-get install -y --no-install-recommends "$deb"
dpkg -s scmixer | grep -E '^(Version|Depends):'
test -x /usr/lib/scmixer/engine/vendor/VSTPlugin/plugins/host
test -f /usr/lib/scmixer/engine/vendor/VSTPlugin/plugins/VSTPlugin.so
if ldd /usr/lib/scmixer/scmixer | grep 'not found'; then
    echo "Bibliothèques introuvables après installation" >&2
    exit 1
fi
# Session de test seulement : serveur PipeWire sans matériel (pilote factice), gestionnaire de session et bus D-Bus.
apt-get install -y --no-install-recommends pipewire wireplumber dbus-daemon
# sclang (QtWebEngine) refuse de démarrer en root : les essais tournent sous un compte ordinaire.
id musicien >/dev/null 2>&1 || useradd -m musicien
exec runuser -u musicien -- bash -euo pipefail -c '
cd
export XDG_RUNTIME_DIR=$HOME/run QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software
mkdir -m 700 -p "$XDG_RUNTIME_DIR"
logs() {
    for f in scmixer.log pipewire.log wireplumber.log; do
        echo "--- $f"
        cat "$f" 2>/dev/null || true
    done
}
fail() {
    echo "ÉCHEC : $*" >&2
    logs
    exit 1
}
scmixer --check-qml || fail "chargement QML sans écran"

dbus-daemon --session --fork --address="unix:path=$XDG_RUNTIME_DIR/bus"
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
pipewire >pipewire.log 2>&1 &
for _ in $(seq 20); do pw-cli info 0 >/dev/null 2>&1 && break; sleep 0.5; done
pw-cli info 0 >/dev/null 2>&1 || fail "PipeWire ne répond pas"
wireplumber >wireplumber.log 2>&1 &

scmixer >scmixer.log 2>&1 &
app=$!
# Requête locale à l’API du moteur : affiche le statut HTTP et le corps, échoue hors 2xx.
api() {
    node -e "
const [method, path, body] = process.argv.slice(1);
fetch(\"http://127.0.0.1:3100/api\" + path, {
  method,
  headers: { \"content-type\": \"application/json\" },
  body: body || undefined,
})
  .then(async (r) => {
    const text = await r.text();
    console.log(text);
    process.exit(r.ok ? 0 : 1);
  })
  .catch((e) => {
    console.error(e.message);
    process.exit(2);
  });
" "$@"
}
for _ in $(seq 60); do api GET /state >/dev/null 2>&1 && break; sleep 0.5; done
api GET /state >/dev/null || fail "l’API du moteur ne répond pas sur 127.0.0.1:3100"
echo "API du moteur joignable"
# L’interface demande elle-même un démarrage au premier état reçu (EngineAutoStart) : selon l’ordre d’arrivée,
# la création de la tranche ou la demande de démarrage peut tomber pendant une transition et recevoir 409.
# On réessaie donc jusqu’à un état stable, sans présumer de qui a lancé scsynth.
created=
for _ in $(seq 60); do
    if api POST /sources "{\"name\":\"Essai\",\"firstChannel\":1,\"width\":2}" >source.json; then
        created=1
        break
    fi
    sleep 0.5
done
[ -n "$created" ] || fail "création d’une tranche stéréo : $(cat source.json)"
champ() {
    node -p "require(\"./state.json\").engine.$1"
}
status=
: >start.json
for _ in $(seq 180); do
    api GET /state >state.json || fail "lecture de l’état du moteur : $(cat state.json)"
    status=$(champ status)
    case $status in
    running) break ;;
    failed) fail "démarrage du moteur : $(champ error)" ;;
    stopped) api POST /engine/start >start.json || echo "Démarrage refusé, nouvel essai : $(cat start.json)" ;;
    esac
    sleep 0.5
done
[ "$status" = running ] || fail "moteur dans l’état $status après 90 s ; dernière réponse au démarrage : $(cat start.json)"
echo "Moteur démarré (scsynth $(champ scsynthPid))"
# Les ports du client JACK peuvent apparaître dans PipeWire un peu après la réponse de démarrage.
# Conserver la paire de relevés validée. Une seconde interrogation peut
# observer un autre instant. Éviter aussi SIGPIPE avec grep -q et pipefail.
ports_ok=false
for _ in $(seq 20); do
    if pw-link -o >outputs.txt && pw-link -i >inputs.txt &&
        grep -Fxq SCMixer:out_1 outputs.txt && grep -Fxq SCMixer:in_1 inputs.txt; then
        ports_ok=true
        break
    fi
    sleep 0.5
done
"$ports_ok" || fail "Ports JACK SCMixer absents. Sorties : $(head -20 outputs.txt) Entrées : $(head -20 inputs.txt)"
echo "Ports JACK SCMixer présents dans PipeWire"

# Fermer SCMixer arrête son moteur : plus aucun scsynth ne doit rester (procps absent des images minimales).
# Un processus terminé mais non récupéré (état Z) ne compte pas : dans un conteneur, le PID 1 ne récupère
# pas toujours les orphelins.
scsynth_actif() {
    local stat comm state
    for stat in /proc/[0-9]*/stat; do
        read -r _ comm state _ <"$stat" 2>/dev/null || continue
        [ "$comm" = "(scsynth)" ] && [ "$state" != Z ] && return 0
    done
    return 1
}
kill -TERM "$app"
code=0
wait "$app" || code=$?
for _ in $(seq 20); do scsynth_actif || break; sleep 0.5; done
scsynth_actif && fail "scsynth encore actif après la fermeture (code de sortie $code) : $(grep -h scsynth /proc/[0-9]*/stat)"
echo "SCMixer fermé (code $code), moteur arrêté"
'
