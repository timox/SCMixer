import QtQuick
import QtQuick.Controls.Basic as Basic
import SCMixer.Theme

// Pied du gabarit de dialogue (audit M-8) : action destructive à gauche (`leading`), espace,
// puis Annuler et OK alignés à droite ; jamais en pleine largeur ; filet haut.
// Les boutons sont des Button du style ; aucun libellé standard de Qt (anglais) : chaque bouton porte son texte.
Basic.DialogButtonBox {
    id: control
    property Item leading: null
    readonly property bool hasLeading: !!leading && leading.visible
    visible: count > 0 || hasLeading
    alignment: Qt.AlignRight
    // Ordre M-8 sur toutes les plateformes : Annuler puis OK, l'action d'acceptation à l'extrême droite.
    buttonLayout: Basic.DialogButtonBox.GnomeLayout
    spacing: Theme.space2
    padding: Theme.space4
    leftPadding: Theme.space6 + (hasLeading ? leading.width + Theme.space4 : 0)
    rightPadding: Theme.space6
    implicitHeight: Math.max(implicitContentHeight, hasLeading ? leading.implicitHeight : 0) + topPadding + bottomPadding
    delegate: Button {}
    onLeadingChanged: if (leading) leading.parent = control
    Binding {
        when: !!control.leading
        target: control.leading
        property: "x"
        value: Theme.space6
    }
    Binding {
        when: !!control.leading
        target: control.leading
        property: "y"
        value: (control.height - (control.leading ? control.leading.height : 0)) / 2
    }
    background: Item {
        Rectangle {
            width: parent.width
            height: 1
            color: Theme.borderHairline
        }
    }
}
