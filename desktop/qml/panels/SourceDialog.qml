import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Popup {
    id: dialog
    required property var resource
    property var sources: null
    property var device: ({})
    property var source: null
    readonly property string sourceId: source?.id || ""
    // Capacité annoncée par TimoxVasio, sinon la borne du moteur (256 canaux) : une source ne dépend pas de
    // l'inventaire TimoxVasio, SCMixer déclare lui-même les entrées qu'il utilise.
    readonly property int announcedCapacity: device?.inputChannelCount || 0
    readonly property int capacity: announcedCapacity || 256
    property var inputs: []
    property var otherInputs: []
    // Applications clientes de TimoxVasio : [{ application, pid, outputChannels }] (GET /api/sources/applications).
    property var applications: []
    property string applicationsError: ""
    property var previewSource: null
    property string errorText: ""
    property string previewError: ""
    property int revision: 0
    property int previewRevision: 0
    property bool pending: false
    property alias rowsColumn: rows
    readonly property bool compact: width < Theme.sidePanelWidth
    readonly property int channels: inputs.reduce((n, input) => n + input.width, 0)
    readonly property string invalid: {
        if (!inputs.length) return qsTr("Ajoutez au moins une entrée.")
        // Contournement défaut Qt 6.12 QV4-CLONEBLOCK : voir desktop/docs/defaut-qt-v4-cloneblock.md
        for (let i = 0; i < inputs.length; ++i) {
            const input = inputs[i]
            if (inputs.slice(0, i).some(item => overlaps(item, input)))
                return qsTr("Les entrées %1 recouvrent des canaux déjà choisis dans cette source.").arg(range(inputs[i]))
        }
        return ""
    }
    readonly property var proposed: nextInput(2)
    modal: true
    focus: true
    parent: Overlay.overlay
    anchors.centerIn: parent
    padding: compact ? Theme.space5 : Theme.space5 * 2
    width: Math.min(600, parent ? Math.max(0, parent.width - Theme.space5 * 2) : 600)
    height: Math.min(content.implicitHeight + 2 * padding, parent ? parent.height - Theme.space5 * 2 : 720)
    closePolicy: pending ? Popup.NoAutoClose : Popup.CloseOnEscape
    background: Rectangle { radius: Theme.radiusCard; color: Theme.bgSurface; border.color: Theme.actionBorder }

    function range(p) { return p.width === 1 ? String(p.first) : p.first + "–" + (p.first + p.width - 1) }
    function channelTitle(p) { return p.width === 1 ? qsTr("Entrée %1").arg(range(p)) : qsTr("Entrées %1").arg(range(p)) }
    function overlaps(a, b) { return a.first < b.first + b.width && b.first < a.first + a.width }
    function owners(p) { return otherInputs.filter(other => overlaps(p, other)) }
    function position(index) {
        const first = 1 + inputs.slice(0, index).reduce((n, p) => n + p.width, 0)
        return range({first, width: inputs[index]?.width || 1})
    }
    function choices(size, row) {
        const free = [], used = []
        const step = size === 2 && device?.pairAlignment === "odd" ? 2 : 1
        for (let first = 1; first + size - 1 <= capacity; first += step) {
            const p = {first, width: size}, other = owners(p)
            const item = {first, width: size, text: channelTitle(p), sharing: other.length}
            if (other.length) item.text += " · " + [...new Set(other.map(owner => owner.sourceName))].join(", ")
            if (row < 0 && inputs.some(input => overlaps(input, p))) continue
            if (other.length) used.push(item)
            else free.push(item)
        }
        if (row >= 0 && !free.concat(used).some(option => option.first === inputs[row]?.first) && inputs[row])
            free.push({first: inputs[row].first, width: size, text: channelTitle(inputs[row])})
        return used.length ? free.concat([{divider: true, text: qsTr("Déjà utilisées")}],used) : free
    }
    function nextInput(size) {
        const available = choices(size, -1).filter(p => !p.divider)
        return available.sort((a,b) => a.sharing - b.sharing || a.first - b.first)[0] || null
    }
    function nearestFree(index) {
        const p = inputs[index]
        if (!p) return null
        return choices(p.width, index).filter(c => !c.divider && !c.sharing
            && !inputs.some((input, i) => i !== index && overlaps(input,c)))
            .sort((a,b) => Math.abs(a.first - p.first) - Math.abs(b.first - p.first))[0] || null
    }
    function refreshSources() {
        const list = []
        for (let i = 0; i < (sources?.count || 0); ++i) {
            const s = sources.get(i)
            if (s.id === sourceId) continue
            for (const p of s.inputs || []) list.push(Object.assign({}, p, {sourceId: s.id, sourceName: s.displayName || s.name}))
        }
        if (JSON.stringify(list) !== JSON.stringify(otherInputs)) {
            otherInputs = list
            if (opened) schedulePreview()
        }
    }
    function openFor(s) {
        ++revision
        source = s
        pending = false
        errorText = ""
        deleteButton.armed = false
        nameField.text = s?.name || ""
        refreshSources()
        inputs = (s?.inputs || []).map(p => Object.assign(p.id ? {id:p.id} : {}, {first:p.first,width:p.width}, p.name ? {name:p.name} : {},
                                                          p.feed ? {feed:{application:p.feed.application, channel:p.feed.channel}} : {}))
        refreshApplications()
        if (!s && !inputs.length) {
            const first = nextInput(2) || nextInput(1)
            if (first) addInput(first)
        }
        open()
        schedulePreview()
    }
    function refreshApplications() {
        if (!resource?.applications) return
        const request = revision
        resource.applications(dialog, (list, message) => {
            if (request !== revision) return
            applications = list || []
            applicationsError = message || ""
        })
    }
    // Sorties d'application proposées pour une entrée de largeur size, plus l'alimentation courante si elle
    // n'est plus proposée (application fermée) pour qu'elle ne disparaisse pas en silence.
    function feedChoices(size, current) {
        const list = [{feed: null, text: qsTr("Aucune · route faite dans TimoxVasio")}]
        for (const app of applications) {
            const name = app.application.replace(/\.exe$/i, "")
            for (const channel of app.outputChannels) {
                if (size === 2 && (channel % 2 !== 1 || !app.outputChannels.includes(channel + 1))) continue
                list.push({feed: {application: app.application, channel},
                           text: size === 2 ? qsTr("%1 · sorties %2–%3").arg(name).arg(channel).arg(channel + 1)
                                            : qsTr("%1 · sortie %2").arg(name).arg(channel)})
            }
        }
        if (current && !list.some(c => sameFeed(c.feed, current)))
            list.push({feed: current, text: qsTr("%1 · sortie %2 (absente)").arg(current.application).arg(current.channel)})
        return list
    }
    function sameFeed(a, b) {
        return !!a && !!b && a.application.toLowerCase() === b.application.toLowerCase() && a.channel === b.channel
    }
    function schedulePreview() {
        ++previewRevision
        previewSource = null
        previewError = ""
        errorText = ""
        if (visible && !invalid && resource?.preview) previewTimer.restart()
    }
    function fields() {
        return {name: nameField.text.trim(), inputs: inputs.map(p => {
            const input = {first:p.first,width:p.width}
            if (p.id) input.id = p.id
            if (p.name?.trim()) input.name = p.name.trim()
            if (p.feed) input.feed = {application: p.feed.application, channel: p.feed.channel}
            return input
        })}
    }
    function addInput(input) { if (input) inputs = inputs.concat([{first: input.first, width: input.width}]) }
    function change(index, patch) { inputs = inputs.map((p,i) => i === index ? Object.assign({},p,patch) : p) }
    function removeAt(index) { if (inputs.length > 1) inputs = inputs.filter((p,i) => i !== index) }
    function move(from, to) {
        if (to < 0 || to >= inputs.length || from === to) return false
        const list = inputs.slice()
        list.splice(to, 0, list.splice(from, 1)[0])
        inputs = list
        return true
    }
    function moveAt(from,y) {
        for (let i = 0; i < rowsRepeater.count; ++i) {
            const row = rowsRepeater.itemAt(i)
            if (row && y <= row.y + row.height) return move(from, i)
        }
        return move(from, rowsRepeater.count - 1)
    }
    function focusRow(index) { rowsRepeater.itemAt(index)?.focusHandle() }
    function duplicates(index) {
        const matches = previewSource?.inputs?.[index]?.sameNameAs || []
        return matches.map(id => {
            const other = otherInputs.find(p => p.id === id)
            if (other) return other.sourceName + " · " + range(other)
            const own = previewSource.inputs.find(p => p.id === id)
            return own ? previewSource.displayName + " · " + range(own) : id
        }).join(", ")
    }
    function submit(removing = false) {
        if (!resource || pending || (!removing && invalid)) return
        const request = ++revision
        pending = true
        errorText = ""
        const finish = (ok, message) => {
            if (request !== revision) return
            pending = false
            if (ok) close()
            else errorText = message
        }
        if (removing) resource.remove(sourceId, dialog, finish)
        else resource.save(sourceId, fields(), dialog, finish)
    }
    onCapacityChanged: if (visible && !source && !inputs.length) addInput(nextInput(2) || nextInput(1))
    onInputsChanged: schedulePreview()
    onClosed: { ++revision; ++previewRevision; previewTimer.stop() }
    Timer {
        id: previewTimer
        interval: 120
        onTriggered: {
            if (!dialog.visible || dialog.invalid || !dialog.resource?.preview) return
            const request = dialog.previewRevision
            dialog.resource.preview(dialog.sourceId, dialog.fields(), dialog, (result, message) => {
                if (request !== dialog.previewRevision || !dialog.visible) return
                dialog.previewSource = result
                dialog.previewError = message || ""
            })
        }
    }
    Connections {
        target: dialog.sources
        enabled: dialog.visible
        function onRowsInserted() { dialog.refreshSources() }
        function onRowsRemoved() { dialog.refreshSources() }
        function onModelReset() { dialog.refreshSources() }
        ignoreUnknownSignals: true
        function onConfigurationChanged() { dialog.refreshSources() }
    }
    contentItem: ColumnLayout {
        id: content
        spacing: Theme.graphSectionGap
        RowLayout {
            Label { text: dialog.source ? qsTr("Modifier la source") : qsTr("Nouvelle source"); color: Theme.textStrong; font.pixelSize: Theme.fontPanelTitle; font.weight: Font.DemiBold }
            Label { text: dialog.sourceId; color: Theme.textSecondary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal }
        }
        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            Layout.preferredHeight: body.implicitHeight
            implicitHeight: body.implicitHeight
            contentWidth: availableWidth
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                id: body
                enabled: !dialog.pending
                width: scroll.availableWidth
                spacing: Theme.graphSectionGap
                Label { text: qsTr("Nom de la source"); color: Theme.textSecondary }
                Styled.TextField {
                    id: nameField
                    objectName: "field-name"
                    Layout.fillWidth: true
                    Accessible.name: qsTr("Nom de la source")
                    placeholderText: dialog.previewSource?.defaultName || qsTr("Nom par défaut du moteur")
                    onTextEdited: dialog.schedulePreview()
                }
                Label { text: qsTr("PAIRES D’ENTRÉE   ·   Dans l’ordre de traitement"); color: Theme.textStrong; font.pixelSize: Theme.fontSmall }
                ColumnLayout {
                    id: rows
                    Layout.fillWidth: true
                    Repeater {
                        id: rowsRepeater
                        model: dialog.inputs.length
                        SourcePairRow { Layout.fillWidth: true; editor: dialog }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.graphControlGap
                    ActionButton {
                        objectName: "pair-add"
                        label: qsTr("+ Ajouter une paire")
                        enabled: !!dialog.proposed
                        onClicked: dialog.addInput(dialog.proposed)
                    }
                    Label {
                        visible: !!dialog.proposed
                        topPadding: Theme.graphControlGap
                        text: (dialog.proposed?.sharing ? qsTr("Moins partagée · %1") : qsTr("Libre · %1")).arg(dialog.proposed ? dialog.range(dialog.proposed) : "")
                        color: Theme.textSecondary
                    }
                    ActionButton { label: qsTr("+ Mono"); enabled: !!dialog.nextInput(1); onClicked: dialog.addInput(dialog.nextInput(1)) }
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("CARTE DES ENTRÉES   ·   TimoxVasio · %1").arg(dialog.announcedCapacity ? qsTr("%1 entrées").arg(dialog.announcedCapacity) : qsTr("capacité non lue, 256 entrées au plus"))
                    color: Theme.textStrong; font.pixelSize: Theme.fontSmall; wrapMode: Text.Wrap
                }
                SourcePairMap { Layout.fillWidth: true; visible: dialog.capacity > 0; editor: dialog }
                Label {
                    Layout.fillWidth: true; padding: Theme.graphSectionGap
                    text: qsTr("%1 · %2 canaux traités dans une seule tranche et une seule chaîne. Les changements de canaux sont appliqués avec un fondu enchaîné.")
                        .arg(dialog.inputs.every(p => p.width === 2) ? (dialog.inputs.length === 1 ? qsTr("1 paire") : qsTr("%1 paires").arg(dialog.inputs.length)) : (dialog.inputs.length === 1 ? qsTr("1 entrée") : qsTr("%1 entrées").arg(dialog.inputs.length))).arg(dialog.channels)
                    color: Theme.textSecondary; wrapMode: Text.Wrap
                    background: Rectangle { radius: Theme.radiusSmall; color: Theme.bgPanel }
                }
                Repeater {
                    model: dialog.inputs.length
                    Pane {
                        required property int index
                        readonly property var input: dialog.inputs[index] || ({})
                        readonly property var owners: dialog.owners(input)
                        readonly property var replacement: owners.length ? dialog.nearestFree(index) : null
                        visible: owners.length > 0
                        Layout.fillWidth: true
                        padding: Theme.graphSectionGap
                        background: Rectangle { color: Theme.cautionBg; radius: Theme.radiusSmall }
                        contentItem: RowLayout {
                            Label {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: qsTr("●  %1 partagées avec %2.").arg(dialog.channelTitle(input)).arg([...new Set(owners.map(p => p.sourceName))].join(", "))
                                color: Theme.warn; wrapMode: Text.Wrap
                            }
                            ActionButton { visible: !!replacement; label: qsTr("Utiliser %1").arg(replacement ? dialog.range(replacement) : ""); onClicked: dialog.change(index,{first:replacement.first}) }
                        }
                    }
                }
                ErrorBanner { Layout.fillWidth: true; text: dialog.errorText || dialog.invalid || dialog.previewError || dialog.applicationsError; onDismissed: { dialog.errorText = ""; dialog.previewError = ""; dialog.applicationsError = "" } }
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: dialog.compact ? 2 : 4
            ConfirmButton {
                id: deleteButton
                Layout.columnSpan: dialog.compact ? 2 : 1
                visible: !!dialog.source
                enabled: !dialog.pending
                text: qsTr("Supprimer la source…")
                confirmText: qsTr("Supprimer « %1 » ?").arg(dialog.source?.displayName || dialog.source?.name || dialog.sourceId)
                onConfirmed: dialog.submit(true)
            }
            Item { visible: !dialog.compact; Layout.fillWidth: true }
            ActionButton { label: qsTr("Annuler"); enabled: !dialog.pending; onClicked: dialog.close() }
            ActionButton { objectName: "button-submit"; label: qsTr("Enregistrer"); variant: "primary"; enabled: !dialog.pending && !dialog.invalid && !dialog.previewError; onClicked: dialog.submit() }
        }
    }
}

