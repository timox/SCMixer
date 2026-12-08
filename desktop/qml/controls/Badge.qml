import QtQuick
import SCMixer.Theme

// Badge teinté : fond = couleur de catégorie ou d'état teintée, texte = couleur pleine, mono 10 px
// (9 px avec `small`), rayon radiusTag. Tons : source, stage, plugin, bus, out, ok, bypass, mute, accent, neutral.
Rectangle {
    id: badge
    property string text: ""
    property string tone: "neutral"
    property bool small: false
    readonly property var tones: ({
        source: [Theme.catSource, Theme.catSourceBg],
        stage: [Theme.catStage, Theme.catStageBg],
        plugin: [Theme.catPlugin, Theme.catPluginBg],
        bus: [Theme.catBus, Theme.catBusBg],
        out: [Theme.catOut, Theme.catOutBg],
        ok: [Theme.ok, Theme.okFaint],
        bypass: [Theme.bypass, Theme.bypassFaint],
        mute: [Theme.mute, Theme.muteFaint],
        accent: [Theme.accent, Theme.accentFaint],
        neutral: [Theme.textSecondary, Theme.bgSubtle]
    })
    readonly property var colors: tones[tone] || tones.neutral

    implicitWidth: caption.implicitWidth + 2 * Theme.space1
    implicitHeight: caption.implicitHeight + Theme.space1
    radius: Theme.radiusTag
    color: colors[1]
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    Text {
        id: caption
        anchors.centerIn: parent
        text: badge.text
        color: badge.colors[0]
        font.family: Theme.fontMono
        font.pixelSize: badge.small ? Theme.fontMonoTiny : Theme.fontMonoSmall
    }
}
