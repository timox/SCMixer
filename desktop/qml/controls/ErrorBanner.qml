import QtQuick
import SCMixer.Theme

// Message d'erreur de l'API, persistant sauf délai explicite.
Rectangle {
    id: banner
    property string text: ""
    property int timeoutMs: 0
    property bool expired: false
    signal dismissed()

    visible: text !== "" && !expired
    implicitHeight: visible ? Math.max(message.implicitHeight, close.implicitHeight) + 10 : 0
    radius: Theme.radiusSmall
    color: Theme.dangerBg
    border.color: Theme.mute

    function dismiss() {
        timeout.stop();
        expired = true;
        dismissed();
    }

    onTextChanged: {
        expired = false;
        if (text === "" || timeoutMs <= 0)
            timeout.stop();
        else
            timeout.restart();
    }

    Timer {
        id: timeout
        interval: banner.timeoutMs
        onTriggered: banner.dismiss()
    }

    Text {
        id: message
        anchors.left: parent.left
        anchors.right: close.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: 6
        wrapMode: Text.WordWrap
        text: banner.text
        color: Theme.textPrimary
        font.pixelSize: Theme.fontSmall
    }
    ActionButton {
        id: close
        objectName: "close-error"
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        text: qsTr("Fermer")
        variant: "ghost"
        Accessible.name: qsTr("Fermer le message d’erreur")
        onClicked: banner.dismiss()
    }
}
