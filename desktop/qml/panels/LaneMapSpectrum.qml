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
    border.color: activeFocus ? Theme.focusRing : frame?.invalidSignal ? Theme.warn : Theme.borderHairline
    border.width: activeFocus ? Theme.focusRingWidth : 1
    readonly property alias measurements: details
    readonly property bool historyMode: view.spectrumPoints[node.point] === "history"
    readonly property string positionName: after ? qsTr("après %1").arg(view.title(lane, after))
                                                : lane?.kind === "band" ? qsTr("en entrée de bande") : qsTr("en entrée du couloir")
    readonly property string caption: (historyMode ? qsTr("Spectrogramme · %1") : qsTr("Mesures · %1")).arg(positionName)
    activeFocusOnTab: true
    Keys.onReturnPressed: details.open()
    Keys.onSpacePressed: details.open()
    Accessible.role: Accessible.Button
    Accessible.onPressAction: details.open()
    Accessible.name: caption

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => menu.popup(probe, eventPoint.position)
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: details.open()
    }
    DragHandler {
        target: null
        onActiveChanged: if (!active) probe.dragEnded(true)
        onActiveTranslationChanged: if (active) probe.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                        centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    LaneMapMenu {
        id: menu
        LaneMapMenuItem {
            text: qsTr("Ajouter depuis la bibliothèque…")
            onTriggered: probe.view.openLibraryAt(probe.node.owner, [probe.after?.id ?? null])
        }
        LaneMapMenuItem {
            text: probe.historyMode ? qsTr("Afficher le spectre instantané") : qsTr("Afficher le spectrogramme")
            onTriggered: probe.view.setSpectrumPoint(probe.node.point, probe.historyMode ? true : "history")
        }
        LaneMapMenuItem {
            text: qsTr("Afficher les mesures")
            onTriggered: details.open()
        }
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
            text: probe.frame?.invalidSignal ? qsTr("Signal invalide détecté") : probe.caption
            color: probe.frame?.invalidSignal ? Theme.warn : Theme.accent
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
            visible: !probe.view.compactCards && !probe.historyMode
            bands: probe.bands
            bandsHz: probe.view.spectrumBandsHz
            barColor: Theme.accent
        }
        ThemeCanvas {
            id: waterfall
            objectName: "lane-spectrogram-" + probe.node.point
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !probe.view.compactCards && probe.historyMode && !!probe.frame
            Accessible.role: Accessible.Graphic
            Accessible.name: qsTr("Spectrogramme en tiers d’octave. Graves en bas, aigus en haut, présent à droite.")
            readonly property int capacity: 96
            property var columns: []
            readonly property var sample: probe.historyMode ? probe.frame : null
            onSampleChanged: {
                if (!sample) columns = [];
                else if (columns[columns.length - 1] !== sample) columns = columns.slice(1 - capacity).concat([sample]);
                requestPaint();
            }
            onVisibleChanged: if (visible) requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                ctx.fillStyle = Theme.bgInset;
                ctx.fillRect(0, 0, width, height);
                const dx = width / capacity;
                for (let x = 0; x < columns.length; ++x) {
                    const values = columns[x].bands;
                    const dy = height / values.length;
                    for (let y = 0; y < values.length; ++y) {
                        const db = values[y];
                        ctx.fillStyle = db >= 0 ? Theme.warn : Theme.accent;
                        ctx.globalAlpha = Math.min(1, Math.max(0, (db + 72) / 72));
                        ctx.fillRect(Math.floor((capacity - columns.length + x) * dx), Math.floor(height - (y + 1) * dy),
                                     Math.ceil(dx), Math.ceil(dy));
                    }
                }
                ctx.globalAlpha = 1;
            }
        }
        Text {
            visible: !probe.view.compactCards && probe.historyMode && !!probe.frame
            Layout.fillWidth: true
            font.pixelSize: Theme.fontCaption
            color: Theme.textSecondary
            elide: Text.ElideRight
            text: qsTr("↑ 20 Hz – 20 kHz   → Temps")
        }
    }

    Styled.Dialog {
        id: details
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: probe.caption
        help: qsTr("La sonie intégrée et les anomalies sont conservées tant que ce point est mesuré.")
        function format(value, unit, decimals) {
            return Number.isFinite(value) ? value.toLocaleString(Qt.locale(), "f", decimals) + " " + unit : "—";
        }
        readonly property var rows: [
            [qsTr("Crête"), "peakDb", "dBFS", 1],
            [qsTr("Crête vraie estimée ×4"), "truePeakDbtp", "dBTP", 1],
            [qsTr("RMS · 400 ms"), "rmsDb", "dBFS", 1],
            [qsTr("Facteur de crête"), "crestDb", "dB", 1],
            [qsTr("Composante continue · 400 ms"), "dcOffset", "%", 2],
            [qsTr("Corrélation stéréo"), "correlation", "", 2],
            [qsTr("Sonie momentanée · 400 ms"), "momentaryLufs", "LUFS", 1],
            [qsTr("Sonie à court terme · 3 s"), "shortLufs", "LUFS", 1],
            [qsTr("Sonie intégrée"), "integratedLufs", "LUFS", 1],
            [qsTr("Plage de sonie"), "loudnessRangeLu", "LU", 1]
        ]
        contentItem: ColumnLayout {
            spacing: Theme.space2
            Text {
                Layout.fillWidth: true
                visible: !probe.frame || !!probe.frame?.invalidSignal
                color: Theme.warn
                wrapMode: Text.Wrap
                text: !probe.frame ? qsTr("Aucune mesure disponible") : qsTr("Échantillon invalide ou dénormalisé détecté. Vérifiez la mesure avant cette étape.")
            }
            RowLayout {
                visible: details.visible && probe.frame?.stereoRms?.length === 2
                Layout.fillWidth: true
                spacing: Theme.space3
                ThemeCanvas {
                    id: phase
                    objectName: "lane-measure-phase"
                    Layout.preferredHeight: Theme.space6 * 4
                    Layout.preferredWidth: Layout.preferredHeight
                    readonly property var sample: visible ? probe.frame : null
                    Accessible.role: Accessible.Graphic
                    Accessible.name: qsTr("Ellipse de corrélation stéréo")
                    onSampleChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.reset();
                        ctx.fillStyle = Theme.bgInset;
                        ctx.fillRect(0, 0, width, height);
                        const size = Math.min(width, height) / 2 - Theme.space1;
                        ctx.translate(width / 2, height / 2);
                        ctx.strokeStyle = Theme.borderStrong;
                        ctx.beginPath();
                        ctx.moveTo(-size, 0);
                        ctx.lineTo(size, 0);
                        ctx.moveTo(0, -size);
                        ctx.lineTo(0, size);
                        ctx.stroke();
                        if (!sample?.stereoRms) return;
                        const left = sample.stereoRms[0], right = sample.stereoRms[1];
                        if (!(left + right > 0)) return;
                        const rho = sample.correlation ?? 0;
                        const residual = Math.sqrt(Math.max(0, 1 - rho * rho));
                        const scale = size / (left + right);
                        ctx.strokeStyle = rho < 0 ? Theme.warn : Theme.accent;
                        ctx.lineWidth = 2;
                        ctx.beginPath();
                        // Ellipse de covariance tournée dans le repère différence / somme.
                        for (let i = 0; i <= 96; ++i) {
                            const angle = 2 * Math.PI * i / 96;
                            const l = left * Math.cos(angle);
                            const r = right * (rho * Math.cos(angle) + residual * Math.sin(angle));
                            const x = (r - l) * scale, y = -(l + r) * scale;
                            if (i === 0) ctx.moveTo(x, y);
                            else ctx.lineTo(x, y);
                        }
                        ctx.stroke();
                    }
                }
                Text {
                    Layout.fillWidth: true
                    color: Theme.textSecondary
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.fontSmall
                    text: qsTr("Image stéréo sur 400 ms. Une ligne verticale indique un signal mono. Une ligne horizontale indique une annulation en mono.")
                }
            }
            Repeater {
                model: details.visible ? details.rows : []
                delegate: RowLayout {
                    id: row
                    required property var modelData
                    readonly property var value: probe.frame?.[modelData[1]]
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: row.modelData[0]
                        color: Theme.textPrimary
                        font.pixelSize: Theme.fontNormal
                        elide: Text.ElideRight
                    }
                    Text {
                        objectName: "lane-measure-" + row.modelData[1]
                        text: details.format(row.modelData[1] === "dcOffset" && Number.isFinite(row.value) ? row.value * 100 : row.value, row.modelData[2], row.modelData[3])
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontNormal
                        color: Theme.textStrong
                    }
                }
            }
        }
    }
}
