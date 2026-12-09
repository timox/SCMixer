import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Item {
    id: panel
    required property string titre
    property string sousTitre: ""
    property string titreMenu: titre
    property Component outilsEntete: null
    property var famille: null
    default property alias contenu: body.data
    readonly property alias fenetreFlottante: satellite
    property bool ouvert: true
    property bool disponible: true
    property bool dansOnglet: true
    property bool flottant: false
    property bool echangeable: true
    readonly property bool ancre: dansOnglet && disponible && ouvert && !flottant
    readonly property var espace: panel.Window.window
    visible: ancre
    SplitView.minimumWidth: 160
    // Une section repliée annonce la hauteur de ses seules commandes encore visibles.
    property real hauteurCompacte: -1
    readonly property real hauteurRepliee: Math.ceil(Math.max(entete.implicitHeight, entete.Layout.minimumHeight)
                                                      + pile.spacing + 2 * pile.anchors.margins + Math.max(0, hauteurCompacte))
    property real hauteurChoisie: -1
    onHauteurCompacteChanged: if (hauteurCompacte < 0) hauteurChoisie = -1
    SplitView.minimumHeight: hauteurCompacte >= 0 ? hauteurRepliee : 88
    readonly property var colonne: panel.SplitView.view
    readonly property bool seul: colonne?.elementsVisibles?.length === 1
    readonly property real hauteurDisponible: colonne ? colonne.height - colonne.minimum(false) + panel.SplitView.minimumHeight : 0
    SplitView.maximumHeight: hauteurChoisie >= 0 && (seul || hauteurCompacte >= 0)
        ? Math.max(SplitView.minimumHeight, Math.min(hauteurDisponible, hauteurChoisie))
        : hauteurCompacte >= 0 ? hauteurRepliee : Infinity

    Window {
        id: satellite
        title: panel.titre + " — SCMixer"
        transientParent: panel.Window.window
        palette: panel.espace ? panel.espace.palette : Qt.application.palette
        color: Theme.bgPanel
        width: 680
        height: 340
        minimumWidth: Math.max(250, panel.SplitView.minimumWidth)
        minimumHeight: 120
        visible: panel.disponible && panel.flottant && panel.ouvert && panel.Window.window.visible
        onClosing: (event) => {
            panel.flottant = false
            event.accepted = false
        }
    }

    Rectangle {
        parent: panel.flottant ? satellite.contentItem : panel
        anchors.fill: parent
        color: Theme.bgSurface
        radius: Theme.radiusWindow
        border.width: panel.espace?.cibleDepot === panel ? 3 : 1
        border.color: panel.espace?.cibleDepot === panel ? Theme.accent : Theme.borderStrong
        ColumnLayout {
            id: pile
            anchors.fill: parent
            anchors.margins: 4
            InsertFailureBanner {
                Layout.fillWidth: true
                failures: panel.flottant ? panel.espace?.store?.insertFailures || [] : []
                onInspect: (sourceId, instanceId) => panel.espace.afficherInsert(sourceId, instanceId)
            }
            RowLayout {
                id: entete
                Layout.minimumHeight: 41
                Layout.fillWidth: true
                CommandePanneau {
                    text: "▾"
                    Accessible.name: "Replier " + panel.titre
                    Layout.preferredWidth: 32
                    onClicked: {
                        panel.flottant = false
                        panel.ouvert = false
                    }
                }
                Label {
                    Layout.fillWidth: true
                    topPadding: familleLabel.visible ? familleLabel.implicitHeight + 1 : 0
                    Label {
                        id: familleLabel
                        visible: !!panel.famille && (panel.flottant || panel.espace?.personnel === true)
                        text: panel.famille?.label || ""
                        color: panel.famille?.color || Theme.textSecondary
                        font.pixelSize: Theme.fontSmall
                    }
                    Label {
                        x: parent.contentWidth + Theme.graphControlGap
                        anchors.baseline: parent.baseline
                        width: Math.max(0, parent.width - x)
                        visible: !!panel.sousTitre && width > 0
                        text: panel.sousTitre
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fontSmall
                        color: Theme.textSecondary
                    }
                    text: panel.titre
                    font.pixelSize: Theme.fontPanelTitle
                    font.weight: Font.DemiBold
                    color: Theme.textStrong
                    elide: Text.ElideRight
                    MouseArea {
                        anchors.fill: parent
                        objectName: "dragTitle"
                        enabled: panel.echangeable && !panel.flottant
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property point origine
                        property bool deplacement: false
                        Styled.ToolTip.visible: containsMouse && !pressed
                        Styled.ToolTip.delay: 600
                        Styled.ToolTip.text: "Glisser sur un autre panneau pour échanger leurs places"
                        onPressed: mouse => {
                            origine = mapToGlobal(mouse.x, mouse.y)
                            deplacement = false
                        }
                        onPositionChanged: mouse => {
                            if (!pressed) return
                            const point = mapToGlobal(mouse.x, mouse.y)
                            if (Math.hypot(point.x - origine.x, point.y - origine.y) >= Qt.styleHints.startDragDistance)
                                deplacement = true
                            if (deplacement)
                                panel.espace.cibleDepot = panel.espace.chercherCible(panel, point.x, point.y)
                        }
                        onReleased: mouse => {
                            const point = mapToGlobal(mouse.x, mouse.y)
                            const dest = deplacement && panel.espace.chercherCible(panel, point.x, point.y)
                            panel.espace.cibleDepot = null
                            if (dest) panel.espace.echanger(panel, dest)
                        }
                        onCanceled: if (panel.espace) panel.espace.cibleDepot = null
                    }
                }
                Loader {
                    active: panel.outilsEntete !== null
                    visible: active
                    sourceComponent: panel.outilsEntete
                }
                CommandePanneau {
                    objectName: "detachButton"
                    text: panel.flottant ? "↙" : "↗"
                    font.pixelSize: Theme.fontTitle
                    Layout.preferredWidth: 32
                    Accessible.name: panel.flottant ? qsTr("Rattacher le panneau") : qsTr("Détacher le panneau")
                    Styled.ToolTip.text: Accessible.name
                    Styled.ToolTip.visible: hovered || visualFocus
                    Styled.ToolTip.delay: 450
                    onClicked: panel.flottant = !panel.flottant
                }
            }
            Item {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
            }
        }
        MouseArea {
            id: bord
            objectName: "panel-bottom-resize"
            anchors.bottom: parent.bottom
            width: parent.width
            height: 6
            visible: panel.ancre && (panel.seul || panel.hauteurCompacte >= 0)
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeVerCursor
            property real origine
            property real hauteurInitiale
            onPressed: mouse => {
                origine = mapToGlobal(mouse.x, mouse.y).y
                hauteurInitiale = panel.height
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                panel.hauteurChoisie = Math.max(panel.SplitView.minimumHeight, Math.min(panel.hauteurDisponible,
                    hauteurInitiale + mapToGlobal(mouse.x, mouse.y).y - origine))
                panel.SplitView.preferredHeight = panel.hauteurChoisie
            }
            Rectangle {
                anchors.centerIn: parent
                width: 32
                height: 2
                radius: Theme.radiusHair
                color: bord.containsMouse || bord.pressed ? Theme.accent : Theme.borderStrong
            }
        }
    }
}
