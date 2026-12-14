pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme

// Mesure du spectre posée sur un lien de la carte (point « couloir@étape ») : spectre du mid en tiers
// d'octave juste après l'étape. Le nœud d'analyse lit le bus sans l'écrire : aucun effet sur le son.
// Clic droit : « Retirer la mesure ». Glisser : place la carte, comme les autres blocs.
Rectangle {
    id: probe
    required property var view
    required property var node
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var lane: view.lanes.find(l => l.id === node.owner)
    readonly property var after: (lane?.steps || []).find(s => s.id === node.after)
    readonly property var frame: view.spectra[node.point]
    readonly property var bands: frame?.bands || []
    objectName: "lane-spectrum-point-" + node.point
    radius: Theme.radiusCard
    color: Theme.bgRaised
    border.color: Theme.borderHairline
    border.width: 1
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Spectre après %1").arg(after ? view.title(lane, after) : "")

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => menu.popup(probe, eventPoint.position)
    }
    DragHandler {
        target: null
        onActiveChanged: if (!active) probe.dragEnded(true)
        onActiveTranslationChanged: if (active) probe.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                        centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    LaneMapMenu {
        id: menu
        LaneMapMenuTitle { text: qsTr("Mesure du spectre") }
        LaneMapMenuItem {
            objectName: "lane-menu-spectrum-remove-" + probe.node.point
            text: qsTr("Retirer la mesure")
            onTriggered: probe.view.setSpectrumPoint(probe.node.point, false)
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space2
        spacing: Theme.space1
        Text {
            Layout.fillWidth: true
            text: qsTr("Spectre · après %1").arg(probe.after ? probe.view.title(probe.lane, probe.after) : "?")
            color: Theme.textStrong
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
        }
        Text {
            objectName: "lane-spectrum-unplaced-" + probe.node.point
            Layout.fillWidth: true
            visible: probe.view.spectrumUnplaced.includes(probe.node.point)
            text: qsTr("Non mesuré : l’étape n’a pas de nœud actif dans le moteur")
            color: Theme.warn
            font.pixelSize: Theme.fontCaption
            wrapMode: Text.Wrap
        }
        Text {
            objectName: "lane-spectrum-levels-" + probe.node.point
            Layout.fillWidth: true
            visible: Number.isFinite(probe.frame?.peakDb)
            text: {
                if (!visible) return "";
                const peak = qsTr("%1 dBFS").arg(probe.frame.peakDb.toLocaleString(Qt.locale(), "f", 1));
                const loudness = probe.frame.momentaryLufs;
                if (loudness === undefined) return peak;
                return qsTr("%1 · %2 LUFS M").arg(peak).arg(Number.isFinite(loudness) ? loudness.toLocaleString(Qt.locale(), "f", 1) : "−∞");
            }
            color: Theme.textStrong
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
        }
        LaneSpectrum {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !probe.view.compactCards
            bands: probe.bands
            bandsHz: probe.view.spectrumBandsHz
            barColor: Theme.accent
            muted: probe.lane?.mute === true
        }
    }
}
