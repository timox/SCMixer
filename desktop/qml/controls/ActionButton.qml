import QtQuick
import SCMixer.Style as Styled

// Bouton d'action : bouton partagé du style SCMixer (variantes primary, ghost, subtle, danger ;
// tailles standard, compact, small). `label` reste un alias de `text`.
Styled.Button {
    id: button
    property alias label: button.text
    Accessible.role: Accessible.Button
}
