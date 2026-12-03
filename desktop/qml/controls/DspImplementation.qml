import SCMixer.Style as Styled
import SCMixer.Settings
import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../espace"

CommandePanneau {
    id: view
    property var dspLibrary: null
    property var descriptors: ({})
    property var value: ({})
    property var context: ({})
    property var docs: []
    property string apiBase: ""
    property var client: null
    property bool openOnGraph: false
    property string graphName: {
        const pattern = appliedVariant?.def || implementation?.synthDef || implementation?.def || "";
        return pattern.includes("{width}") ? (context.width ? pattern.replace("{width}", String(context.width)) : "") : pattern;
    }
    property var appliedVariant: null
    property var dspTarget: ({})
    readonly property string targetId: dspTarget?.targetId || ""
    property string stage: ""
    readonly property string noteScope: DspNoteKeys.scope(dspTarget?.scope || "", stage)
    readonly property bool hasVariants: !!client && descriptors.variants === true && !!targetId && !!stage
        && (dspTarget.scope === "source" || dspTarget.scope === "output")
    property bool copyRequested: false
    readonly property var variantDrafts: new Map()
    implicitHeight: 28
    implicitWidth: 32 + (hasVariants ? 28 : 0)
    padding: 0
    rightPadding: hasVariants ? 28 : 0
    Accessible.name: qsTr("Fiche DSP — %1").arg(descriptors.label || implementationKey)
    Styled.ToolTip.text: Accessible.name
    Styled.ToolTip.visible: (hovered && !duplicate.hovered) || visualFocus
    Styled.ToolTip.delay: 450
    contentItem: Item {
        Rectangle {
            anchors.centerIn: parent
            width: 12
            height: 15
            radius: Theme.radiusXs
            color: "transparent"
            border.color: view.hovered || view.visualFocus ? Theme.text : Theme.dim
            Column {
                anchors.centerIn: parent
                spacing: 2
                Rectangle { width: 6; height: 1; color: parent.parent.border.color }
                Rectangle { width: 4; height: 1; color: parent.parent.border.color }
            }
        }
    }
    CommandePanneau {
        id: duplicate
        objectName: "duplicate-synthdef"
        visible: view.hasVariants
        enabled: !view.popup || !view.popup.visible
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 28
        height: parent.height
        text: "⧉"
        Accessible.name: qsTr("Dupliquer ce traitement")
        Styled.ToolTip.visible: hovered
        Styled.ToolTip.text: Accessible.name
        onClicked: { view.copyRequested = true; view.openSheet() }
    }
    property url notesLocation: String(StandardPaths.writableLocation(StandardPaths.AppLocalDataLocation)) + "/dsp-notes.ini"
    property string noteKey: ""
    property string hoveredControl: ""
    property var hoveredRow: null
    readonly property var highlightedKeys: hoveredRow ? hoveredRow.keys : []
    property var popup: null
    readonly property var implementation: descriptors.implementation || (descriptors.synthDefs || []).find(function (entry) {
        return entry.id === view.value.model;
    }) || ((descriptors.synthDefs || []).length === 1 ? descriptors.synthDefs[0] : null)
    readonly property bool available: !!implementation
    readonly property string implementationKey: implementation ? implementation.id || implementation.name : ""
    objectName: "toggle-dsp-implementation"
    onGraphNameChanged: if (popup?.visible) popup.close()
    onTargetIdChanged: if (popup?.visible) popup.close()
    onNoteScopeChanged: if (popup && popup.visible) popup.close()
    onImplementationKeyChanged: if (popup && popup.visible) popup.close()
    onClicked: openSheet()
    function openSheet() {
        if (!popup) popup = windowFactory.createObject(view);
        if (popup.visible) {
            popup.close();
            return;
        }
        noteKey = encodeURIComponent(noteScope
            + "|" + implementationKey);
        popup.show();
        popup.requestActivate();
    }

    readonly property var functions: (implementation ? implementation.functions || [] : []).filter(view.matchesWidth)
    readonly property var signatures: (implementation ? implementation.calls || [] : []).filter(view.matchesWidth)
    readonly property var localDocs: signatures.reduce(function (links, call) {
        if (call.doc && !links.some(function (link) { return link.name === call.doc; }))
            links.push({ name: call.doc, url: "https://doc.sccode.org/Classes/" + call.doc + ".html" });
        return links;
    }, docs.filter(function (entry) { return entry.url; }))

    function matchesWidth(entry) {
        return !entry.width || (entry.width === "mono" && view.context.width === 1)
            || (entry.width === "stereoOrMore" && view.context.width >= 2)
            || (entry.width === "multichannel" && view.context.width > 2);
    }
    function helpUrl(doc) {
        return apiBase.replace(/\/$/, "") + "/api/supercollider/help/" + encodeURIComponent(doc.name);
    }
    function signature(call) {
        return call.name + "(" + call.arguments.join(", ") + ")";
    }
    function highlightControl(key, active) {
        if (popup && popup.visible && (active || hoveredControl === key))
            hoveredControl = active ? key : "";
    }
    function fieldLabel(key) {
        var field = (descriptors.fields || []).find(function (entry) { return entry.key === key; });
        return field ? field.label : key;
    }
    function accessLabel(access, keys) {
        return ({
            direct: qsTr("Réglable"), derived: keys.length ? qsTr("Calculé via une commande") : qsTr("Calculé, sans commande"),
            action: qsTr("Action"), api: qsTr("API"), fixed: qsTr("Fixe"), signal: qsTr("Signal du graphe")
        })[access] || "";
    }
    function escapeHtml(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    function codeText(text) {
        return escapeHtml(text).replace(/ /g, "&nbsp;").replace(/\r?\n/g, "<br/>");
    }
    function formatCode(code) {
        var pattern = /\/\/[^\n]*|"(?:\\.|[^"\\])*"|[~\\][A-Za-z_]\w*|\b(?:var|arg|if|true|false|nil)\b|\b[A-Z][A-Za-z0-9_]*\b|\b\d+(?:\.\d+)?\b/g;
        var out = "", offset = 0, match;
        while ((match = pattern.exec(code)) !== null) {
            var token = match[0];
            var color = token.startsWith("//") ? Theme.codeComment
                : token[0] === '"' ? Theme.codeString : /^\d/.test(token) ? Theme.codeNumber : Theme.codeIdent;
            out += codeText(code.slice(offset, match.index)) + '<span style="color:' + color + '">' + codeText(token) + '</span>';
            offset = match.index + token.length;
        }
        return out + codeText(code.slice(offset));
    }

    component ParameterRow: Rectangle {
        id: row
        property string argumentName: ""
        property string access: ""
        property string impact: ""
        property var keys: []
        property var constraint: ({})
        readonly property bool emphasized: hover.hovered || keys.includes(view.hoveredControl) && view.hoveredControl !== ""
        Layout.fillWidth: true
        implicitHeight: copy.implicitHeight + 20
        radius: Theme.radiusLg
        color: emphasized ? Theme.dspHighlightBg : Theme.panel
        border.color: emphasized ? Theme.dspHighlight : Theme.line
        ColumnLayout {
            id: copy
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 5
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: row.argumentName
                    color: Theme.text
                    font.bold: true
                    font.family: "Consolas"
                    wrapMode: Text.Wrap
                }
                Text {
                    text: view.accessLabel(row.access, row.keys)
                    color: row.keys.length ? Theme.accent : Theme.dim
                    font.pixelSize: Theme.fontSmall
                }
            }
            Text {
                Layout.fillWidth: true
                text: row.impact
                color: Theme.text
                font.pixelSize: Theme.fontNormal
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: row.keys.length > 0
                text: qsTr("Réglages liés · %1").arg(row.keys.map(view.fieldLabel).join(" · "))
                color: Theme.accent
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: !!row.constraint.project
                text: qsTr("Choix SCMixer · %1").arg(row.constraint.project || "")
                color: Theme.warn
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: !!row.constraint.supercollider
                text: qsTr("Contrainte SuperCollider · %1").arg(row.constraint.supercollider || "")
                color: Theme.dim
                wrapMode: Text.Wrap
            }
        }
        HoverHandler {
            id: hover
            onHoveredChanged: {
                if (hovered)
                    view.hoveredRow = row;
                else if (view.hoveredRow === row)
                    view.hoveredRow = null;
            }
        }
    }

    Component {
        id: windowFactory
        ApplicationWindow {
            id: details
            objectName: "dsp-dialog"
            transientParent: view.Window.window
            flags: Qt.Window | Qt.WindowTitleHint | Qt.WindowSystemMenuHint | Qt.WindowCloseButtonHint | Qt.WindowMaximizeButtonHint
            minimumWidth: 430
            minimumHeight: 340
            width: 650
            height: 700
            color: Theme.panel
            Shortcut { sequence: "Escape"; enabled: details.active; onActivated: details.close() }
            title: qsTr("Fiche DSP — %1").arg(view.descriptors.label || qsTr("SuperCollider"))
            palette: MixerPalette {}
            onClosing: {
                if (transientParent) transientParent.requestActivate();
                view.copyRequested = false;
                view.hoveredRow = null;
                view.hoveredControl = "";
                if (body.item)
                    body.item.saveNotes();
            }

            Loader {
                anchors.fill: parent
                anchors.margins: 12
                id: body
                active: details.visible
                sourceComponent: ColumnLayout {
                    spacing: 10
                    function saveNotes() {
                        notes.sync();
                        if (variantEditor.item) variantEditor.item.keepDraft();
                    }
                    Settings { id: notes; category: "DSP"; location: view.notesLocation }
                    Text {
                        Layout.fillWidth: true
                        text: {
                            var info = view.implementation || {};
                            var name = info.name || info.ugen || "";
                            var def = view.graphName || info.synthDef || info.def || "";
                            return name + "  ·  " + def;
                        }
                        font.bold: true
                        font.family: "Consolas"
                        color: Theme.accent
                        wrapMode: Text.Wrap
                    }
                    TabBar {
                        id: sections
                        implicitWidth: 0
                        spacing: 0
                        readonly property real tabWidth: availableWidth / (view.hasVariants ? 6 : 5)
                        property bool variantsVisited: false
                        Component.onCompleted: { if (view.copyRequested) currentIndex = 3; else if (view.openOnGraph && view.graphName) currentIndex = 5 }
                        Layout.fillWidth: true
                        onCurrentIndexChanged: if (currentIndex === 3) variantsVisited = true
                        TabButton { objectName: "dsp-parameters-tab"; width: sections.tabWidth; text: qsTr("Paramètres") }
                        TabButton { objectName: "dsp-code-tab"; width: sections.tabWidth; text: qsTr("Code"); enabled: !!(view.implementation || {}).code }
                        TabButton { objectName: "dsp-notes-tab"; width: sections.tabWidth; text: qsTr("Notes") }
                        TabButton {
                            objectName: "dsp-variants-tab"
                            visible: view.hasVariants
                            width: visible ? sections.tabWidth : 0
                            text: qsTr("Variantes")
                        }
                        TabButton { objectName: "dsp-help-tab"; width: sections.tabWidth; text: qsTr("Aide"); enabled: view.localDocs.length > 0 }
                        TabButton { objectName: "dsp-graph-tab"; width: sections.tabWidth; text: qsTr("Graphe"); enabled: !!view.client && !!view.graphName }

                    }
                    StackLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        currentIndex: sections.currentIndex
                        ScrollView {
                            id: definitions
                            clip: true
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            ColumnLayout {
                                width: definitions.availableWidth
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    visible: view.signatures.length > 0
                                    text: qsTr("Fonctions et arguments")
                                    color: Theme.text
                                    font.bold: true
                                }
                                Repeater {
                                    model: view.signatures
                                    delegate: Text {
                                        required property var modelData
                                        objectName: "dsp-signature-" + modelData.name
                                        Layout.fillWidth: true
                                        text: view.signature(modelData)
                                        wrapMode: Text.WrapAnywhere
                                        color: Theme.accent
                                        font.family: "Consolas"
                                        font.pixelSize: Theme.fontNormal
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    color: Theme.dim
                                    wrapMode: Text.Wrap
                                    text: (view.implementation || {}).summary || ""
                                    visible: text !== ""
                                }
                                Repeater {
                                    model: Object.keys((view.implementation || {}).controls || {})
                                    delegate: ParameterRow {
                                        required property string modelData
                                        objectName: "dsp-control-" + modelData
                                        argumentName: view.fieldLabel(modelData)
                                        access: "direct"
                                        keys: [modelData]
                                        impact: view.implementation.controls[modelData]
                                    }
                                }
                                Repeater {
                                    model: view.functions
                                    delegate: ColumnLayout {
                                        id: functionGroup
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 5
                                        Text {
                                            Layout.topMargin: 8
                                            Layout.fillWidth: true
                                            text: functionGroup.modelData.name
                                            color: Theme.accent
                                            font.bold: true
                                            wrapMode: Text.Wrap
                                        }
                                        Repeater {
                                            model: functionGroup.modelData.parameters
                                            delegate: ParameterRow {
                                                required property var modelData
                                                objectName: "dsp-argument-" + modelData.name
                                                argumentName: modelData.name
                                                access: modelData.access
                                                keys: modelData.controls
                                                impact: modelData.impact
                                                constraint: modelData.constraint || ({})
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        ScrollView {
                            id: codeArea
                            clip: true
                            contentWidth: availableWidth
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            ColumnLayout {
                                width: codeArea.availableWidth
                                spacing: 8
                                Text {
                                    Layout.fillWidth: true
                                    visible: !!view.appliedVariant
                                    text: view.appliedVariant ? qsTr("Formule appliquée · %1").arg(view.appliedVariant.name) : ""
                                    textFormat: Text.PlainText
                                    color: Theme.accent
                                    wrapMode: Text.Wrap
                                }
                                TextArea {
                                    Layout.fillWidth: true
                                    visible: !!view.appliedVariant
                                    text: view.appliedVariant ? view.formatCode(view.appliedVariant.formula || "") : ""
                                    color: Theme.text
                                    font.family: "Consolas"
                                    textFormat: TextEdit.RichText
                                    readOnly: true
                                    wrapMode: TextEdit.WrapAnywhere
                                    background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                    text: view.appliedVariant && view.appliedVariant.note
                                          ? qsTr("Note de la variante appliquée · %1").arg(view.appliedVariant.note) : ""
                                    textFormat: Text.PlainText
                                    color: Theme.dim
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: view.appliedVariant ? qsTr("Code d’origine · %1").arg((view.implementation || {}).source || "")
                                                               : (view.implementation || {}).source || ""
                                    color: Theme.accent
                                    font.family: "Consolas"
                                }
                                Text {
                                    Layout.fillWidth: true
                                    color: Theme.dim
                                    wrapMode: Text.Wrap
                                    text: (view.implementation || {}).fixed || ""
                                    visible: text !== ""
                                }
                                TextArea {
                                    objectName: "dsp-source-code"
                                    Layout.fillWidth: true
                                    readOnly: true
                                    selectByMouse: true
                                    textFormat: TextEdit.RichText
                                    wrapMode: TextEdit.WrapAnywhere
                                    color: Theme.text
                                    font.family: "Consolas"
                                    text: view.formatCode((view.implementation || {}).code || "")
                                    background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
                                }
                            }
                        }
                        ScrollView {
                            clip: true
                            TextArea {
                                id: noteEditor
                                objectName: "dsp-note-editor"
                                wrapMode: TextEdit.Wrap
                                placeholderText: qsTr("Note personnelle pour ce traitement et ce modèle")
                                Accessible.name: qsTr("Note personnelle")
                                color: Theme.text
                                background: Rectangle { color: Theme.bg; radius: Theme.radiusMd; border.color: Theme.line }
                                property bool loaded: false
                                Component.onCompleted: {
                                    notes.sync();
                                    text = String(notes.value(view.noteKey, ""));
                                    loaded = true;
                                }
                                onTextChanged: if (loaded) notes.setValue(view.noteKey, text)
                            }
                        }
                        Loader {
                            id: variantEditor
                            active: view.hasVariants && sections.variantsVisited
                            sourceComponent: DspVariants {
                                drafts: view.variantDrafts
                                copyOnOpen: view.copyRequested
                                client: view.client
                                scope: view.dspTarget.scope
                                targetLabel: view.context.targetLabel || (view.targetId === "master" ? "Master" : view.targetId === "cue" ? "Cue" : qsTr("la source"))
                                target: view.targetId
                                stage: view.stage.replace(/\//g, ".")
                                modelId: view.implementationKey
                                appliedVariant: view.appliedVariant
                            }
                        }
                        ColumnLayout {
                            id: help
                            property var request: null
                            function loadClass(name) {
                                if (!/^\w+$/.test(name)) return;
                                if (request) request.abort();
                                article.text = qsTr("Chargement de %1…").arg(name);
                                var xhr = new XMLHttpRequest();
                                request = xhr;
                                xhr.onreadystatechange = function () {
                                    if (help.request !== xhr || xhr.readyState !== XMLHttpRequest.DONE) return;
                                    article.text = xhr.status === 200 ? xhr.responseText : qsTr("Aide locale indisponible pour %1.").arg(name);
                                    scroll.contentItem.contentY = 0;
                                };
                                xhr.open("GET", view.helpUrl({name: name}));
                                xhr.send();
                            }
                            onVisibleChanged: if (visible && view.localDocs.length && !request) loadClass(view.localDocs[0].name)
                            Component.onDestruction: if (request) { var old = request; request = null; old.abort(); }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 4
                                Repeater {
                                    model: view.localDocs
                                    delegate: Button {
                                        required property var modelData
                                        objectName: "doc-" + modelData.name
                                        readonly property string url: view.helpUrl(modelData)
                                        text: modelData.name
                                        onClicked: help.loadClass(modelData.name)
                                    }
                                }
                            }
                            ScrollView {
                                id: scroll
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                contentWidth: availableWidth
                                clip: true
                                TextArea {
                                    id: article
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.Wrap
                                    textFormat: TextEdit.RichText
                                    color: Theme.text
                                    onLinkActivated: function(link) { help.loadClass(String(link).split("/").pop()) }
                                }
                            }
                        }
                        Loader {
                            active: sections.currentIndex === 5
                            sourceComponent: DspGraph { library: view.dspLibrary; synthDef: view.graphName }
                        }
                    }
                }
            }
        }
    }
}
