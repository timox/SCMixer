import QtQuick
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import SCMixer.Theme

// Gabarit unique de dialogue (audit M-8) : titre, bouton Fermer, phrase d'aide facultative, contenu,
// pied DialogButtonBox. Largeur par défaut dialogWidth (480), bornée par la fenêtre.
// Pas de standardButtons : leurs libellés seraient ceux de Qt, en anglais (audit G-06).
Basic.Dialog {
    id: control
    property string help: ""
    modal: true
    width: Math.min(Theme.dialogWidth, Basic.Overlay.overlay ? Basic.Overlay.overlay.width - Theme.space6 : Theme.dialogWidth)
    padding: Theme.space6
    topPadding: Theme.space4
    font.pixelSize: Theme.fontNormal

    background: Rectangle {
        color: Theme.bgSurface
        radius: Theme.radiusCard
        border.color: Theme.borderStrong
    }
    header: ColumnLayout {
        spacing: Theme.space1
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.space4
            Layout.leftMargin: Theme.space6
            Layout.rightMargin: Theme.space4
            Basic.Label {
                Layout.fillWidth: true
                text: control.title
                elide: Text.ElideRight
                color: Theme.textStrong
                font.pixelSize: Theme.fontTitle
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
            Button {
                objectName: "dialog-close"
                variant: "subtle"
                text: "✕"
                Accessible.name: qsTr("Fermer")
                onClicked: control.reject()
            }
        }
        Basic.Label {
            visible: control.help !== ""
            Layout.fillWidth: true
            Layout.leftMargin: Theme.space6
            Layout.rightMargin: Theme.space6
            text: control.help
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
    }
    footer: DialogButtonBox {}
}
