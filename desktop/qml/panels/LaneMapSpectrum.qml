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
    readonly property string pointKey: view.spectrumKey(node.point)
    readonly property var channels: view.measuredChannels(node.point)
    readonly property var stats: view.probeStats[pointKey]
    readonly property var frame: view.spectra[pointKey]
    readonly property var bands: frame?.bands || []
    objectName: "lane-spectrum-point-" + node.point
    radius: Theme.radiusCard
    color: Theme.bgRaised
    border.color: activeFocus ? Theme.focusRing : frame?.invalidSignal ? Theme.warn : Theme.borderHairline
    border.width: activeFocus ? Theme.focusRingWidth : 1
    readonly property alias measurements: details
    readonly property var selected: view.visibleFields(node.point)
    function toggleField(key, on) {
        if (selected.includes(key) === on) return;
        view.setVisibleFields(node.point, on ? selected.concat([key]) : selected.filter(k => k !== key));
    }
    function reading(field, compact) {
        const key = field[1], value = frame?.[key];
        const unit = compact ? field[4] : field[2];
        const number = key === "dcOffset" ? value * 100 : value;
        const text = Number.isFinite(value) ? number.toLocaleString(Qt.locale(), "f", field[3])
                   : key === "momentaryLufs" && value === null ? "−∞" : "—";
        return unit ? text + " " + unit : text;
    }
    readonly property bool historyMode: view.spectrumPoints[node.point] === "history"
    readonly property string positionName: after ? qsTr("après %1").arg(view.title(lane, after))
                                                : lane?.kind === "band" ? qsTr("en entrée de bande") : qsTr("en entrée du couloir")
    readonly property var pair: {
        if (channels?.width === 2 && channels.first === 1) return view.probePair(node.point)
        if (lane?.width !== 2 || channels || lane.kind !== "source") return null
        const index = view.sourceModel?.indexOf(lane.sourceId) ?? -1
        const inputs = index >= 0 ? view.sourceModel.get(index)?.inputs : null
        return inputs?.length === 1 && inputs[0].width === 2 ? {first:inputs[0].first} : null
    }
    readonly property var levels: frame?.stereoRms?.length === 2
        ? Array.from(frame.stereoRms, v => 20 * Math.log10(Math.max(0.000001, v))) : frame?.channelRmsDb || []
    function channelName(index) {
        if (!frame?.stereoRms) return String(index + 1)
        const side = index ? qsTr("D") : qsTr("G")
        return ((pair?.first ?? channels?.first ?? 1) + index) + " " + side
    }
    readonly property string channelText: pair?.first ? qsTr("Entrées %1 · ").arg(view.channelRange(pair.first,2))
                                                   : pair?.sum ? qsTr("Sortie de somme · 1–2 · ") : channels ? qsTr("Can. %1 · ").arg(view.channelRange(channels.first, channels.width))
                                                   : lane?.width > 2 ? qsTr("Tous · ") : ""
    readonly property string caption: channelText + (historyMode ? qsTr("Spectrogramme · %1") : qsTr("Mesures · %1")).arg(positionName)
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
            text: qsTr("Comparer les sondes…")
            onTriggered: probe.view.compareProbes(probe.pointKey)
        }
        LaneMapMenuItem {
            text: qsTr("Enregistrer les mesures…")
            enabled: !!probe.view.probeLog && !probe.view.probeLog.active && !!probe.frame
            onTriggered: probe.view.prepareLog(probe.pointKey)
        }
        LaneMapMenuItem {
            text: qsTr("Bilan de qualité…")
            onTriggered: probe.view.openHistory()
        }
        LaneMapMenuItem {
            text: qsTr("Analyser un WAV…")
            onTriggered: probe.view.openWave()
        }
        LaneMapMenuItem {
            text: qsTr("Choisir les mesures affichées…")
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
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space1
            Text {
                Layout.fillWidth: true
                text: probe.frame?.invalidSignal ? qsTr("Signal invalide détecté") : probe.pair?.sum ? qsTr("Sortie de somme") : probe.caption
                color: probe.frame?.invalidSignal ? Theme.warn : Theme.accent
                font.pixelSize: Theme.fontCaption
                elide: Text.ElideRight
            }
            Text {
                objectName: "probe-clip-" + probe.pointKey
                text: (probe.stats?.clips ? "● CLIP " : "○ CLIP ") + (probe.stats?.windows ? probe.stats.clips : "—")
                      + (probe.stats?.overs ? " · TP " + probe.stats.overs : "")
                color: probe.stats?.clips || probe.stats?.overs ? Theme.warn : Theme.textSecondary
                font.bold: true
                font.pixelSize: Theme.fontCaption
                Accessible.name: qsTr("Fenêtres à 0 dBFS ou plus et dépassements de crête vraie estimée. %1").arg(text)
            }
        }
        Text {
            objectName: "lane-spectrum-unplaced-" + probe.node.point
            Layout.fillWidth: true
            visible: probe.view.spectrumUnplaced.includes(probe.pointKey)
            text: qsTr("Non mesuré : l’étape n’a pas de nœud actif dans le moteur")
            color: Theme.warn
            font.pixelSize: Theme.fontCaption
            wrapMode: Text.Wrap
        }
        Text {
            objectName: "lane-spectrum-levels-" + probe.node.point
            Layout.fillWidth: true
            visible: !!probe.frame && !probe.view.compactCards && probe.selected.length > 0
            text: {
                if (!visible) return "";
                const lines = [];
                for (const key of probe.selected) {
                    const field = details.rows.find(f => f[1] === key);
                    if (field) lines.push(probe.reading(field, true));
                }
                return lines.map((v, i) => (i ? (i % 2 ? "  ·  " : "\n") : "") + v).join("");
            }
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Theme.fontMonoTiny
            color: Theme.textStrong
            font.pixelSize: Theme.fontCaption
            elide: Text.ElideRight
        }
        RowLayout {
            objectName: "lane-channel-levels"
            Layout.fillWidth: true
            visible: !probe.view.compactCards && probe.levels.length > 0
            spacing: Theme.space1
            Repeater {
                model: probe.levels.length
                delegate: Rectangle {
                    required property int index
                    readonly property real db: probe.levels[index] ?? -120
                    Layout.fillWidth: true
                    implicitHeight: channelNumber.implicitHeight + Theme.space1
                    color: Theme.bgInset
                    clip: true
                    Rectangle {
                        width: parent.width * Math.min(1, Math.max(0, 1 + parent.db / 60))
                        height: parent.height
                        color: Theme.accent
                        opacity: 0.35
                    }
                    Text {
                        id: channelNumber
                        anchors.centerIn: parent
                        visible: parent.width >= implicitWidth
                        text: probe.channelName(parent.index)
                        color: Theme.textStrong
                        font.pixelSize: Theme.fontCaption
                    }
                    HoverHandler { id: channelHover }
                    ToolTip.visible: channelHover.hovered
                    ToolTip.text: (probe.frame?.stereoRms ? qsTr("%1 · canal local %2 · RMS alternatif %3 dBFS").arg(probe.channelName(index)).arg(index + (probe.channels?.first ?? 1)).arg(db.toFixed(1))
                                              : qsTr("Canal %1 · RMS %2 dBFS").arg(index + 1).arg(db.toFixed(1)))
                }
            }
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
                    if (columns[x].clip || columns[x].over) {
                        ctx.globalAlpha = 1;
                        ctx.fillStyle = Theme.warn;
                        ctx.fillRect(Math.floor((capacity - columns.length + x) * dx), 0, Math.ceil(dx), 4);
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
        help: qsTr("Cochez les valeurs à afficher sur cette carte. Le choix est mémorisé sur ce poste. Les mesures se poursuivent même si vous masquez les chiffres.")
        // Nom complet, clé moteur, unité, décimales et libellé court sur la carte.
        readonly property var rows: [
            [qsTr("Crête"), "peakDb", "dBFS", 1, "dBFS"],
            [qsTr("Crête vraie estimée ×4"), "truePeakDbtp", "dBTP", 1, "dBTP"],
            [qsTr("RMS · 400 ms"), "rmsDb", "dBFS", 1, "RMS dBFS"],
            [qsTr("Facteur de crête"), "crestDb", "dB", 1, "FC dB"],
            [qsTr("Composante continue · 400 ms"), "dcOffset", "%", 2, "% DC"],
            [qsTr("Corrélation stéréo"), "correlation", "", 2, "Corr."],
            [qsTr("Sonie momentanée · 400 ms"), "momentaryLufs", "LUFS", 1, "LUFS M"],
            [qsTr("Sonie à court terme · 3 s"), "shortLufs", "LUFS", 1, "LUFS S"],
            [qsTr("Sonie intégrée"), "integratedLufs", "LUFS", 1, "LUFS I"],
            [qsTr("Plage de sonie"), "loudnessRangeLu", "LU", 1, "LU LRA"]
        ]
        contentItem: ColumnLayout {
            spacing: Theme.space2
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textPrimary
                text: qsTr("CLIP · %1 fenêtres sur %2 à ≥ 0 dBFS · %3 séries · maximum %4 dBFS")
                    .arg(probe.stats?.clips ?? 0).arg(probe.stats?.windows ?? 0).arg(probe.stats?.episodes ?? 0)
                    .arg(probe.stats?.maxDb?.toFixed(2) ?? "—")
                    + "\n" + (probe.stats?.trueWindows
                    ? qsTr("TP · %1 fenêtres au-dessus de 0 dBTP · maximum estimé %2 dBTP").arg(probe.stats.overs).arg(probe.stats.maxTp.toFixed(2))
                    : qsTr("Crête vraie indisponible"))
                    + "\n" + qsTr("Un dépassement indique un risque. Il ne prouve pas une saturation.")
            }
            Styled.Button {
                text: qsTr("Remettre les compteurs à zéro")
                onClicked: probe.view.resetProbe(probe.pointKey)
            }
            Styled.Button {
                text: qsTr("Comparer les sondes…")
                onClicked: { details.close(); probe.view.compareProbes(probe.pointKey) }
            }
            Styled.Button {
                text: qsTr("Enregistrer les mesures…")
                enabled: !!probe.view.probeLog && !probe.view.probeLog.active && !!probe.frame
                onClicked: { details.close(); probe.view.prepareLog(probe.pointKey) }
            }
            Styled.Button {
                objectName: "probe-quality"
                text: qsTr("Bilan de qualité…")
                onClicked: { details.close(); probe.view.openHistory() }
            }
            LaneChannelChoice {
                objectName: "lane-measure-channels"
                Layout.fillWidth: true
                visible: probe.lane?.width > 1
                Accessible.name: qsTr("Canaux mesurés")
                controller: probe.view
                lane: probe.lane
                probePoint: probe.node.point
                channels: probe.channels
                onChosen: range => probe.view.setMeasuredChannels(probe.node.point, range)
            }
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
            RowLayout {
                Layout.fillWidth: true
                Styled.Button {
                    text: qsTr("Aucun chiffre")
                    enabled: probe.selected.length > 0
                    onClicked: probe.view.setVisibleFields(probe.node.point, [])
                }
                Styled.Button {
                    text: qsTr("Crête et LUFS M")
                    onClicked: probe.view.setVisibleFields(probe.node.point, null)
                }
            }
            Repeater {
                model: details.visible ? details.rows : []
                delegate: RowLayout {
                    id: row
                    required property var modelData
                    Layout.fillWidth: true
                    Styled.CheckBox {
                        objectName: "lane-pin-" + row.modelData[1]
                        Layout.fillWidth: true
                        text: row.modelData[0]
                        checked: probe.selected.includes(row.modelData[1])
                        onToggled: probe.toggleField(row.modelData[1], checked)
                    }
                    Text {
                        objectName: "lane-measure-" + row.modelData[1]
                        text: probe.reading(row.modelData, false)
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontNormal
                        color: Theme.textStrong
                    }
                }
            }
        }
    }
}
