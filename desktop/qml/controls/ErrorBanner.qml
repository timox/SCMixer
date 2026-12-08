import QtQuick
import SCMixer.Theme

// Message d'erreur de l'API, fermé au clic ou après quelques secondes.
Rectangle {
    id: banner
    property string text: ""
    property int timeoutMs: 5000
    property bool expired: false
    signal dismissed()

    visible: text !== "" && !expired
    implicitHeight: visible ? message.implicitHeight + 10 : 0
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
        if (text === "")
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
    Text {
        id: close
        objectName: "close-error"
        anchors.right: parent.right
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        text: qsTr("Fermer")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
        MouseArea { anchors.fill: parent; onClicked: banner.dismiss() }
    }
}
