pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme

RowLayout {
    id: rack
    required property var step
    required property bool isFilter
    required property real sampleRate
    signal change(string key, real value)
    spacing: Theme.space2
    readonly property var fields: step.variant.controls
    readonly property var values: fields.map(f => step.variant.values?.[f.name] ?? f["default"])
    readonly property int design: Math.round(values[5] ?? 0)
    readonly property int shape: Math.round(values[4] ?? 0)
    readonly property var labels: isFilter ? [qsTr("Coupure"), "Q", qsTr("Ondulation"), qsTr("Inertie")]
                                         : [qsTr("Boost"), qsTr("Seuil"), qsTr("Crêtes"), qsTr("Retour lent"), qsTr("Plafond")]
    onValuesChanged: curve.requestPaint()
    onSampleRateChanged: curve.requestPaint()

    // Réponse stationnaire du prototype analogique après transformation bilinéaire.
    function response(frequency) {
        const rate = sampleRate || 48000
        const k = Math.tan(Math.PI * Math.min(values[0] / rate, 0.499))
        const x = Math.tan(Math.PI * frequency / rate) / k
        const q = values[1], band = shape === 1 || shape === 2
        if (!design) {
            const delta = 1 - x*x, mid = x/q
            const num = [1,mid,delta,x*x][shape]
            return 10*Math.log10(num*num/(delta*delta + mid*mid))
        }
        const r = Math.abs([x, q*(x-1/x), 1/(q*(x-1/x)), 1/x][shape])
        const n = (design % 2 ? 4 : 8) / (band ? 2 : 1)
        if (design < 3) return -10*Math.log10(1 + Math.pow(r,2*n))
        let t = r
        for (let i=1; i<n; i*=2) t = 2*t*t-1
        return -10*Math.log10(1 + (Math.pow(10,values[2]/10)-1)*t*t)
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.space1
        RowLayout {
            visible: rack.isFilter
            spacing: Theme.space1
            Styled.ComboBox {
                Layout.fillWidth: true
                Layout.preferredWidth: 132
                model: ["Biquad","Butterworth 4","Butterworth 8","Chebyshev 4","Chebyshev 8"]
                Accessible.name: qsTr("Modèle")
                currentIndex: rack.design
                onActivated: index => rack.change("design",index)
            }
            Styled.ComboBox {
                Layout.fillWidth: true
                Layout.preferredWidth: 120
                model: [qsTr("Passe-bas"),qsTr("Passe-bande"),qsTr("Coupe-bande"),qsTr("Passe-haut")]
                Accessible.name: qsTr("Forme")
                currentIndex: rack.isFilter ? rack.shape : 0
                onActivated: index => rack.change("shape",index)
            }
        }
        Repeater {
            model: rack.labels
            delegate: RowLayout {
                id: line
                required property int index
                required property string modelData
                readonly property var field: rack.fields[index]
                readonly property bool logarithmic: field.min > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.space1
                enabled: !rack.isFilter || (index !== 2 || rack.design >= 3)
                         && (index !== 1 || !rack.design || [1,2].includes(rack.shape))
                opacity: enabled ? 1 : Theme.bypassedOpacity
                Label {
                    Layout.preferredWidth: 76
                    text: line.modelData
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                }
                Styled.Slider {
                    id: slider
                    objectName: "lane-" + rack.step.id + "-" + line.field.name
                    Layout.fillWidth: true
                    Accessible.name: line.modelData
                    from: line.logarithmic ? Math.log(line.field.min) : line.field.min
                    to: line.logarithmic ? Math.log(line.field.max) : line.field.max
                    Binding on value {
                        when: !slider.pressed
                        value: line.logarithmic ? Math.log(rack.values[line.index]) : rack.values[line.index]
                        restoreMode: Binding.RestoreNone
                    }
                    readonly property real actual: Math.max(line.field.min,Math.min(line.field.max,line.logarithmic ? Math.exp(value) : value))
                    onMoved: rack.change(line.field.name,actual)
                }
                Label {
                    Layout.preferredWidth: 84
                    horizontalAlignment: Text.AlignRight
                    font.pixelSize: Theme.fontCaption
                    color: Theme.textPrimary
                    text: {
                        const unit = rack.isFilter ? ["Hz","","dB","ms"][line.index] : ["dB","dB","ms","ms","dB"][line.index]
                        return Theme.decimal(slider.actual, unit === "dB" ? 3 : unit === "Hz" ? 0 : 2) + " " + unit
                    }
                }
            }
        }
    }
    ColumnLayout {
        Layout.preferredWidth: 108
        Layout.fillHeight: true
        spacing: Theme.space1
        Canvas {
            id: curve
            Layout.fillHeight: true
            Layout.fillWidth: true
            onPaint: {
                const c = getContext("2d")
                c.fillStyle = Theme.bgSurface
                c.fillRect(0,0,width,height)
                c.beginPath()
                for (let i=0;i<=4;++i) {
                    c.moveTo(i*width/4,0); c.lineTo(i*width/4,height)
                    c.moveTo(0,i*height/4); c.lineTo(width,i*height/4)
                }
                c.lineWidth = 1
                c.strokeStyle = Theme.borderHairline
                c.stroke()
                c.beginPath()
                const top = Math.min(20000,(rack.sampleRate || 48000)*0.499)
                const v = rack.values
                for (let x=0; x<=width; ++x) {
                    const db = rack.isFilter ? rack.response(20*Math.pow(top/20,x/width))
                                  : Math.min(0, -72+84*x/width+v[0]-v[1])+v[4]
                    const y = Math.max(0,Math.min(height,(12-db)*height/(rack.isFilter ? 60 : 84)))
                    if (x===0) c.moveTo(x,y)
                    else c.lineTo(x,y)
                }
                c.strokeStyle = Theme.accent
                c.lineWidth = 1.6
                c.stroke()
            }
        }
        Label {
            Layout.alignment: Qt.AlignHCenter
            color: Theme.textSecondary
            font.pixelSize: Theme.fontCaption
            text: rack.isFilter ? (rack.sampleRate ? qsTr("Réponse · Hz") : qsTr("Aperçu 48 kHz")) : qsTr("Entrée → sortie")
        }
    }
}
