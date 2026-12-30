pragma ComponentBehavior: Bound
import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../controls"
import SCMixer.Theme

Styled.Dialog {
    id: circuitDialog
    objectName: "create-circuit-dialog"
    anchors.centerIn: Overlay.overlay
    modal: true
    readonly property bool choosing: page === "home" || page === "target"
    width: Math.min(choosing ? 760 : Theme.dialogWidth, (Overlay.overlay?.width ?? 800) - Theme.space6)
    component Choice: ActionButton {
        id: choice
        required property string detail
        required property string iconText
        Layout.fillWidth: true
        Layout.preferredWidth: 320
        Layout.preferredHeight: 172
        Accessible.description: detail
        contentItem: ColumnLayout {
            spacing: Theme.space2
            Label {
                text: choice.iconText
                Layout.fillWidth: true
                Layout.fillHeight: true
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: Theme.fontTitle * 2
                color: Theme.accent
            }
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.space3
                text: choice.text + "  →"
                wrapMode: Text.Wrap
                color: Theme.textStrong
                font.pixelSize: Theme.fontTitle
                font.weight: Font.DemiBold
            }
            Label {
                Layout.fillWidth: true
                Layout.leftMargin: Theme.space3
                Layout.rightMargin: Theme.space3
                Layout.bottomMargin: Theme.space4
                wrapMode: Text.Wrap
                text: choice.detail
                color: Theme.textSecondary
            }
        }
    }
    closePolicy: request ? Popup.NoAutoClose : Popup.CloseOnEscape
    title: page === "home" ? qsTr("SCMixer") : page === "sessions" ? qsTr("Rouvrir une session de circuit")
        : page === "target" ? qsTr("Nouveau circuit") : host ? qsTr("Circuit VST3") : qsTr("Circuit Standalone")
    required property var resource
    required property var sources
    required property var physicalOutputs
    property bool probing: false
    property bool connected: false
    signal audioSettingsRequested()
    signal circuitRequested(string id, string target, string name, string savedId)
    property string savedId: ""
    property string page: "home"
    readonly property var sessions: (resource?.list ?? []).filter(p => p.circuit).reverse()
    readonly property var availableOutputChannels: probing ? [] : Array.from(physicalOutputs?.channels || [])
    property var circuitSources: []
    function refreshSources() {
        const choices = []
        for (let i = 0; i < (sources?.count ?? 0); ++i) {
            const source = sources.get(i)
            if (source.width > 0 && source.inputs?.length)
                choices.push({id:source.id, name:source.displayName || source.name || source.id, width:source.width})
        }
        circuitSources = choices
        circuitSource.currentIndex = choices.length === 1 ? 0 : -1
    }
    function startCircuit(targetName) {
        resource.dismissError()
        savedId = ""
        deliveryTarget = targetName
        circuitNameField.clear()
        ports = []
        circuitCopy.currentIndex = -1
        if (!host) {
            refreshSources()
            physicalOutputs.refresh()
        }
        page = "form"
        circuitNameField.forceActiveFocus()
    }
    function reopen(id) {
        open()
        page = "sessions"
        savedId = id
        request = resource.openCircuit(id)
    }
    onAboutToShow: page = "home"
    onConnectedChanged: {
        if (!connected && visible) {
            request = 0
            page = "home"
        }
    }
    Connections {
        target: circuitDialog.sources
        enabled: circuitDialog.visible && circuitDialog.page === "form" && !circuitDialog.host
        function onConfigurationChanged() { circuitDialog.refreshSources() }
    }
    Connections {
        target: circuitDialog.resource
        ignoreUnknownSignals: true
        function onCircuitCreated(ticket, id, targetName, name) {
            if (!circuitDialog.request || ticket !== circuitDialog.request) return
            circuitDialog.request = 0
            circuitDialog.close()
            circuitDialog.circuitRequested(id, targetName, name, circuitDialog.savedId)
        }
        function onErrorChanged() {
            if (circuitDialog.resource?.error) circuitDialog.request = 0
        }
    }
    property string deliveryTarget: "vst3"
    property double request: 0
    property var ports: []
    readonly property bool host: deliveryTarget === "vst3"
    readonly property var selectedSource: circuitDialog.circuitSources[circuitSource.currentIndex]
    // Une plage s'arrête au premier trou de l'inventaire ou au prochain port choisi.
    readonly property var ranges: {
        const free = new Set(circuitDialog.availableOutputChannels)
        for (const p of ports)
            for (let i = 0; i < p.width; ++i) free.delete(p.firstChannel + i)
        const runs = []
        let last = null
        for (const c of free) {
            if (!last || c !== last.first + last.count) {
                last = {first:c, count:0}
                runs.push(last)
            }
            ++last.count
        }
        return runs
    }
    readonly property int maxWidth: ranges.reduce((n, r) => Math.max(n, r.count), 0)
    readonly property int portWidth: widthChoice.currentValue?.channels ?? 0
    readonly property var choices: {
        const available = []
        for (const r of ranges)
            for (let offset = 0; offset + portWidth <= r.count && portWidth > 0; ++offset)
                available.push({firstChannel:r.first + offset, width:portWidth})
        return available
    }
    function portLabel(port) {
        return port.width === 1 ? qsTr("Canal %1").arg(port.firstChannel)
            : qsTr("Canaux %1–%2").arg(port.firstChannel).arg(port.firstChannel + port.width - 1)
    }
    function available(port) {
        for (let i = 0; i < port.width; ++i)
            if (!circuitDialog.availableOutputChannels.includes(port.firstChannel + i)) return false
        return true
    }
    readonly property string problem: {
        if (!circuitNameField.text.trim()) return qsTr("Donnez un nom au circuit.")
        if (selectedCopy || host) return ""
        if (!circuitDialog.circuitSources.length) return qsTr("Configurez une source avec des entrées dans le mixeur.")
        if (!selectedSource) return qsTr("Choisissez une source d’entrée.")
        if (!circuitDialog.availableOutputChannels.length) return circuitDialog.physicalOutputs?.error || qsTr("Aucune sortie annoncée. Vérifiez le périphérique audio.")
        if (!ports.length) return qsTr("Choisissez les canaux de sortie.")
        if (!ports.every(p => available(p))) return qsTr("Retirez la sortie devenue indisponible.")
        return ""
    }
    readonly property var copies: (circuitDialog.resource?.list || []).filter(p => p.circuit && p.deliveryTarget === deliveryTarget
        || deliveryTarget === "vst3" && p.circuitTemplate)
    readonly property var selectedCopy: copies[circuitCopy.currentIndex]
    function create() {
        if (!connected || request || problem) return
        const name = circuitNameField.text.trim()
        if (selectedCopy) request = circuitDialog.resource.copyCircuit(name, selectedCopy.id)
        else if (host) request = circuitDialog.resource.saveCircuit(name, "vst3", "", [])
        else request = circuitDialog.resource.saveCircuit(name, "standalone", selectedSource.id, ports)
    }
    contentItem: ColumnLayout {
        spacing: Theme.space2
        Label {
            visible: !circuitDialog.connected
            text: qsTr("Connexion au moteur requise.")
            color: Theme.warn
        }
        Label {
            visible: circuitDialog.choosing
            text: circuitDialog.page === "home" ? qsTr("Que veux-tu faire ?") : qsTr("Quel type de circuit ?")
            color: Theme.textStrong
            font.pixelSize: Theme.fontTitle * 1.4
            font.weight: Font.DemiBold
            Layout.bottomMargin: Theme.space3
        }
        GridLayout {
            visible: circuitDialog.choosing
            columns: circuitDialog.width >= 630 ? 2 : 1
            enabled: circuitDialog.connected
            Layout.fillWidth: true
            columnSpacing: Theme.space4
            Choice {
                visible: circuitDialog.page === "home"
                objectName: "new-circuit"
                iconText: "○ ─ + ─ ○"
                text: qsTr("Nouveau circuit")
                detail: qsTr("Choisir entre VST3 et Standalone.")
                onClicked: circuitDialog.page = "target"
            }
            Choice {
                visible: circuitDialog.page === "home"
                objectName: "reopen-circuit"
                iconText: "↶"
                text: qsTr("Rouvrir une session de circuit")
                detail: qsTr("Retrouver le routage et les réglages enregistrés.")
                onClicked: circuitDialog.page = "sessions"
            }
            Choice {
                visible: circuitDialog.page === "target"
                objectName: "open-vst3-chain-editor"
                iconText: "○ ─ ◇ ─ ○"
                text: qsTr("VST3")
                detail: qsTr("Un effet qui reçoit le son d’un logiciel hôte.")
                onClicked: circuitDialog.startCircuit("vst3")
            }
            Choice {
                visible: circuitDialog.page === "target"
                objectName: "open-standalone-chain-editor"
                iconText: "▥"
                text: qsTr("Standalone")
                detail: qsTr("Une application audio autonome.")
                onClicked: circuitDialog.startCircuit("standalone")
            }
        }
        Label {
            visible: circuitDialog.page === "sessions" && !sessions.count && !circuitDialog.resource?.error
            text: qsTr("Aucune session de circuit enregistrée.")
            color: Theme.textSecondary
        }
        ListView {
            id: sessions
            objectName: "circuit-sessions"
            visible: circuitDialog.page === "sessions" && count > 0
            enabled: circuitDialog.connected && !circuitDialog.request
            Layout.fillWidth: true
            implicitHeight: Math.min(count * (Theme.controlHeight + spacing), 300)
            clip: true
            spacing: Theme.space2
            model: circuitDialog.sessions
            ScrollBar.vertical: Styled.ScrollBar {}
            delegate: ActionButton {
                required property var modelData
                objectName: "reopen-" + modelData.id
                width: sessions.width - Theme.space3
                size: "standard"
                text: (modelData.deliveryTarget === "vst3" ? "VST3" : "Standalone") + " · " + modelData.name + " · " + modelData.id
                onClicked: {
                    circuitDialog.savedId = modelData.id
                    circuitDialog.request = circuitDialog.resource.openCircuit(modelData.id)
                }
            }
        }
        ColumnLayout {
            visible: circuitDialog.page === "form"
            enabled: circuitDialog.connected
            Layout.fillWidth: true
            spacing: Theme.space2
            Label { text: qsTr("Nom du circuit"); color: Theme.textSecondary }
            Styled.TextField {
                id: circuitNameField
                objectName: "circuit-name"
                Layout.fillWidth: true
                maximumLength: 60
                placeholderText: qsTr("Nom du nouveau circuit")
                Accessible.name: placeholderText
                enabled: !circuitDialog.request
            }
            Label { visible: circuitCopy.visible; text: qsTr("Base de travail"); color: Theme.textSecondary }
            Styled.ComboBox {
                id: circuitCopy
                visible: circuitDialog.copies.length > 0
                objectName: "circuit-copy"
                Layout.fillWidth: true
                model: circuitDialog.copies.map(p => p.name)
                currentIndex: -1
                displayText: currentIndex < 0 ? qsTr("Circuit vide") : currentText
                enabled: !circuitDialog.request
            }
            ActionButton {
                text: qsTr("Circuit vide")
                visible: circuitCopy.currentIndex >= 0
                enabled: !circuitDialog.request
                onClicked: circuitCopy.currentIndex = -1
            }
            Label {
                visible: circuitDialog.host && !circuitDialog.selectedCopy
                text: qsTr("Entrée hôte stéréo · sortie stéréo · auxiliaire stéréo si utilisé")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Label {
                visible: !!circuitDialog.selectedCopy
                text: qsTr("La copie conserve le circuit de départ. Le modèle d’origine reste intact.")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            ColumnLayout {
                visible: !circuitDialog.host && !circuitDialog.selectedCopy
                enabled: !circuitDialog.request
                Layout.fillWidth: true
                Label { text: qsTr("Source d’entrée"); color: Theme.textSecondary }
                Styled.ComboBox {
                    id: circuitSource
                    objectName: "circuit-source"
                    Layout.fillWidth: true
                    model: circuitDialog.circuitSources.map(s => qsTr("%1 · %2 canaux").arg(s.name).arg(s.width))
                    currentIndex: -1
                    displayText: currentIndex < 0 ? qsTr("Choisir une source") : currentText
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        text: qsTr("Sorties audio")
                        color: Theme.textSecondary
                    }
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        text: circuitDialog.physicalOutputs?.driverName || ""
                        color: Theme.textSecondary
                    }
                }
                RowLayout {
                    visible: circuitDialog.maxWidth > 0
                    Layout.fillWidth: true
                    Styled.ComboBox {
                        id: widthChoice
                        objectName: "circuit-output-format"
                        Accessible.name: qsTr("Format de sortie")
                        Layout.preferredWidth: 140
                        textRole: "label"
                        model: Array.from({length:circuitDialog.maxWidth}, (_, i) => {
                            const n = i >= 2 || circuitDialog.maxWidth === 1 ? i + 1 : 2 - i
                            return {channels:n, label:n === 1 ? qsTr("Mono") : n === 2 ? qsTr("Stéréo") : qsTr("%1 canaux").arg(n)}
                        })
                    }
                    Styled.ComboBox {
                        objectName: "circuit-output-channels"
                        Accessible.name: qsTr("Choisir les canaux de sortie")
                        Layout.fillWidth: true
                        model: circuitDialog.choices.map(p => circuitDialog.portLabel(p))
                        currentIndex: -1
                        displayText: circuitDialog.ports.length ? qsTr("Ajouter une sortie…") : qsTr("Choisir les canaux…")
                        onActivated: index => {
                            circuitDialog.ports = circuitDialog.ports.concat([circuitDialog.choices[index]])
                            currentIndex = -1
                            selectedPorts.positionViewAtEnd()
                        }
                    }
                }
                ListView {
                    id: selectedPorts
                    visible: count > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.min(contentHeight, 3 * (Theme.compactHeight + Theme.space1))
                    clip: true
                    model: circuitDialog.ports
                    ScrollBar.vertical: Styled.ScrollBar {}
                    delegate: RowLayout {
                        required property var modelData
                        required property int index
                        width: selectedPorts.width - Theme.space3
                        height: Theme.compactHeight + Theme.space1
                        Label {
                            Layout.fillWidth: true
                            color: circuitDialog.available(modelData) ? Theme.textPrimary : Theme.warn
                            text: qsTr("Sortie %1 · %2").arg(index + 1).arg(circuitDialog.portLabel(modelData))
                        }
                        ActionButton {
                            text: qsTr("Retirer")
                            Accessible.name: qsTr("Retirer la sortie %1").arg(index + 1)
                            onClicked: circuitDialog.ports = circuitDialog.ports.filter((p, i) => i !== index)
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: !!text && !circuitDialog.request
                text: circuitDialog.problem || (!circuitDialog.host && !circuitDialog.selectedCopy
                    && circuitDialog.ports.reduce((n, p) => n + p.width, 0) !== circuitDialog.selectedSource?.width
                    ? qsTr("Les largeurs diffèrent. Reliez les canaux dans l’éditeur après la création.") : "")
                color: Theme.textSecondary
            }
        }
        ErrorBanner {
            Layout.fillWidth: true
            text: circuitDialog.resource?.error || ""
            onDismissed: circuitDialog.resource.dismissError()
        }
    }
    footer: Styled.DialogButtonBox {
        ActionButton {
            objectName: "home-audio-settings"
            visible: circuitDialog.page === "home"
            text: qsTr("Configuration audio")
            onClicked: {
                circuitDialog.close()
                circuitDialog.audioSettingsRequested()
            }
        }
        ActionButton {
            objectName: "circuit-back"
            visible: circuitDialog.page !== "home"
            text: qsTr("Retour")
            enabled: !circuitDialog.request
            onClicked: circuitDialog.page = circuitDialog.page === "form" ? "target" : "home"
        }
        ActionButton {
            objectName: "create-circuit-confirm"
            visible: circuitDialog.page === "form"
            variant: "primary"
            text: circuitDialog.request ? qsTr("Création…") : qsTr("Créer et éditer")
            enabled: circuitDialog.connected && !circuitDialog.request && !circuitDialog.problem
            onClicked: circuitDialog.create()
        }
    }
}
