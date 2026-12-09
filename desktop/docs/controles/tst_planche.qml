import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtTest
import SCMixer.Style as Styled
import SCMixer.Theme
import "../../qml/controls"

// Planche des contrôles partagés (direction cible, lot 3), à comparer à la maquette 03-page-etape.
// Lancement : SCMIXER_TEST_FONTS=<desktop/resources/fonts> tst_qml -input docs/controles/tst_planche.qml
TestCase {
    id: test
    name: "PlancheDesControles"
    when: windowShown
    width: 1280
    height: 800
    visible: true

    Rectangle {
        id: sheet
        anchors.fill: parent
        color: Theme.bgPanel

        ColumnLayout {
            x: Theme.space6
            y: Theme.space6
            width: 700
            spacing: Theme.space4

            SectionLabel { text: qsTr("Boutons"); help: qsTr("primary · ghost · subtle · danger, sélectionné, désactivé") }
            GridLayout {
                columns: 7
                rowSpacing: Theme.space2
                columnSpacing: Theme.space2
                Repeater {
                    model: ["standard", "compact", "small"]
                    delegate: Text {
                        required property int index
                        required property string modelData
                        Layout.row: index
                        Layout.column: 0
                        text: modelData
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoNormal
                    }
                }
                Repeater {
                    model: {
                        const cells = []
                        const sizes = ["standard", "compact", "small"]
                        const variants = [["primary", qsTr("Appliquer")], ["ghost", qsTr("Tout réinitialiser")], ["subtle", qsTr("Fiche")],
                                          ["danger", qsTr("Retirer")], ["selected", qsTr("Courbe")], ["disabled", qsTr("Précédente")]]
                        sizes.forEach((size, row) => variants.forEach((v, column) => cells.push({size, row, column: column + 1, variant: v[0], text: v[1]})))
                        return cells
                    }
                    delegate: ActionButton {
                        required property var modelData
                        objectName: modelData.size === "compact" && modelData.variant === "ghost" ? "planche-focus" : ""
                        Layout.row: modelData.row
                        Layout.column: modelData.column
                        size: modelData.size
                        variant: ["primary", "ghost", "subtle", "danger"].includes(modelData.variant) ? modelData.variant : "ghost"
                        checked: modelData.variant === "selected"
                        enabled: modelData.variant !== "disabled"
                        text: modelData.text
                    }
                }
            }

            SectionLabel { text: qsTr("Contrôle segmenté"); help: qsTr("cadre en creux, segment actif accentFaint") }
            RowLayout {
                spacing: Theme.space4
                SegmentedControl { model: [qsTr("Courbe"), qsTr("Avant / après")]; currentIndex: 0 }
                SegmentedControl { model: [qsTr("Mixage"), qsTr("Traitements"), qsTr("Dictionnaire DSP"), qsTr("Mesures")]; currentIndex: 1 }
            }

            SectionLabel { text: qsTr("Interrupteurs et bascules"); help: qsTr("état écrit à côté ; bascules à libellé stable") }
            RowLayout {
                spacing: Theme.space4
                ToggleSwitch { label: qsTr("Active"); stateText: ""; checked: true }
                ToggleSwitch { label: qsTr("Coupure grave"); checked: false }
                Toggle { label: qsTr("Coupure"); checked: true; onColor: Theme.mute }
                Toggle { label: qsTr("Solo"); checked: false }
                Toggle { label: qsTr("S"); checked: true }
                ConfirmButton { text: qsTr("Supprimer") }
            }

            SectionLabel { text: qsTr("Champs"); help: qsTr("valeurs mono alignées à droite, unité incluse") }
            RowLayout {
                spacing: Theme.space4
                Styled.TextField { placeholderText: qsTr("Filtrer les réglages"); Layout.preferredWidth: 220 }
                ValueField { text: "+2,5"; unit: "dB"; Layout.preferredWidth: 96 }
                ValueField { text: "120"; unit: "Hz"; Layout.preferredWidth: 96 }
                ValueField { text: "0,42"; Layout.preferredWidth: 72 }
            }
            RowLayout {
                spacing: Theme.space4
                Styled.CheckBox { text: qsTr("Envoi"); checked: true }
                Styled.CheckBox { text: qsTr("Muet"); checked: false }
                ColumnLayout {
                    spacing: 0
                    Styled.Slider { Layout.preferredWidth: 320; value: 0.56 }
                    RowLayout {
                        Layout.fillWidth: false
                        Layout.preferredWidth: 320
                        Text { text: "−24 dB"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoTiny }
                        Item { Layout.fillWidth: true }
                        Text { text: "+24 dB"; color: Theme.textMuted; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoTiny }
                    }
                }
            }

            SectionLabel { text: qsTr("Badges"); help: qsTr("catégorie ou état teinté, mono 10 px") }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.space2
                Badge { text: "SC"; tone: "stage" }
                Badge { text: "VST3"; tone: "plugin" }
                Badge { text: "2 ch"; tone: "source" }
                Badge { text: "Master"; tone: "out" }
                Badge { text: "bus"; tone: "bus" }
                Badge { text: qsTr("Active"); tone: "ok" }
                Badge { text: qsTr("Contournée"); tone: "bypass" }
                Badge { text: qsTr("Écrêtage"); tone: "mute" }
                Badge { text: qsTr("mesurée"); tone: "neutral" }
                Badge { text: qsTr("étape 6 sur 11"); tone: "neutral"; small: true }
            }

            SectionLabel { text: qsTr("Bulle d'aide"); help: qsTr("bas des canevas Couloirs et Graphe") }
            HintBubble {
                items: [{keys: ["Alt", "←", "→"], text: qsTr("déplacer l’étape")},
                        {keys: ["Entrée"], text: qsTr("ouvrir")},
                        {keys: ["Suppr"], text: qsTr("retirer")}]
            }
        }

        Item {
            id: dialogHost
            x: 780
            y: Theme.space6
            width: 476
            height: 360
        }
    }

    Styled.Dialog {
        id: dialog
        parent: dialogHost
        popupType: Popup.Item
        modal: false
        focus: false
        closePolicy: Popup.NoAutoClose
        width: Theme.dialogWidth
        title: qsTr("Configurer l’espace")
        help: qsTr("Choisissez les panneaux affichés dans cet espace.")
        Label { text: qsTr("Studio · 6 panneaux"); color: Theme.textPrimary }
        footer: Styled.DialogButtonBox {
            leading: ActionButton { variant: "danger"; text: qsTr("Supprimer cet espace…") }
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton { variant: "primary"; text: qsTr("Enregistrer"); DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
        }
    }

    function test_capture() {
        dialog.open()
        tryCompare(dialog, "opened", true)
        const focused = findChild(sheet, "planche-focus")
        focused.forceActiveFocus(Qt.TabFocusReason)
        tryVerify(() => focused.visualFocus)
        waitForRendering(sheet)
        const capture = grabImage(sheet.Window.window.contentItem)
        const destination = Qt.resolvedUrl("planche-controles.png")
        capture.save(destination.toString().slice(Qt.platform.os === "windows" ? 8 : 7))
    }
}
