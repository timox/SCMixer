import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../controls/Theme.js" as Theme

ApplicationWindow {
    id: window
    width: 1120
    height: 680
    minimumWidth: 760
    minimumHeight: 520
    visible: true
    color: Theme.bg
    font.family: "Segoe UI"
    palette: MixerPalette {}

    required property list<Panneau> panneaux
    property bool transfert: false
    property Panneau cibleDepot: null

    function chercherCible(source, x, y) {
        for (const candidat of panneaux) {
            if (candidat === source || !candidat.visible)
                continue
            const point = candidat.mapFromGlobal(x, y)
            if (candidat.contains(point))
                return candidat
        }
        return null
    }

    function echanger(a, b) {
        const depart = a.SplitView.view
        const arrivee = b.SplitView.view
        const i = Array.from(depart.contentChildren).indexOf(a)
        const j = Array.from(arrivee.contentChildren).indexOf(b)
        if (depart === arrivee) {
            depart.moveItem(i, j)
            if (Math.abs(i - j) > 1)
                depart.moveItem(j + (i < j ? -1 : 1), i)
        } else {
            transfert = true
            depart.takeItem(i)
            arrivee.takeItem(j)
            depart.insertItem(i, b)
            arrivee.insertItem(j, a)
            transfert = false
        }
    }

    Item {
        id: corners
        anchors.fill: parent
        z: 10
        Repeater {
            model: window.panneaux
            Jonction {
                required property Panneau modelData
                panel: modelData
                surface: corners
            }
        }
    }

    menuBar: ToolBar {
        visible: window.panneaux.some(p => p.disponible && !p.ouvert)
        implicitHeight: visible ? shelf.implicitHeight + 8 : 0
        background: Rectangle { color: Theme.panel }
        Flow {
            id: shelf
            x: 6
            y: 4
            width: parent.width - 12
            spacing: 4
            Repeater {
                model: window.panneaux
                CommandePanneau {
                    required property Panneau modelData
                    visible: modelData.disponible && !modelData.ouvert
                    text: "▴  " + modelData.titre
                    Accessible.name: "Rouvrir " + modelData.titre
                    onClicked: modelData.ouvert = true
                }
            }
        }
    }

}
