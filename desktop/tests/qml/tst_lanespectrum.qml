import QtQuick
import QtTest
import SCMixer.Theme
import "../../qml/panels"

Item {
    id: root
    width: 240
    height: 160

    Component {
        id: spectrumComponent
        LaneSpectrum {
            width: 200
            height: 132
            bandsHz: Array.from({length: 31}, (_, i) => 1000 * Math.pow(2, (i - 17) / 3))
        }
    }

    TestCase {
        name: "LaneSpectrum"
        when: windowShown

        function paint(item) {
            let painted = false
            item.painted.connect(() => painted = true)
            item.requestPaint()
            tryVerify(() => painted)
            waitForRendering(item)
            return grabImage(item)
        }

        // Plage de la bande éclairée à la couleur de la bande, barres hors plage atténuées, hachure si muet.
        function test_plageBarresEtHachure() {
            const item = createTemporaryObject(spectrumComponent, root, {barColor: Theme.bandLow, range: {fromHz: 20, toHz: 180}})
            verify(!item.measured)
            let image = paint(item)
            verify(String(image.pixel(item.xOf(60), 3)) !== String(image.pixel(item.xOf(8000), 3)))
            item.bands = Array(31).fill(-12)
            verify(item.measured)
            image = paint(item)
            const barY = item.height - 6
            const inBand = image.pixel(item.xOf(100), barY), outBand = image.pixel(item.xOf(1000), barY)
            verify(String(inBand) !== String(outBand))
            verify(String(outBand) !== String(Theme.bgInset))
            const before = String(image.pixel(item.xOf(8000), 10))
            item.muted = true
            image = paint(item)
            let hatched = false
            for (let x = item.xOf(5000); x < item.xOf(12000); ++x)
                if (String(image.pixel(x, 10)) !== before) hatched = true
            verify(hatched)
        }

        function test_echelle() {
            const item = createTemporaryObject(spectrumComponent, root)
            compare(item.yOf(0), item.inset)
            compare(item.yOf(-72), item.height - item.inset)
            compare(item.yOf(-200), item.height - item.inset)
            verify(item.xOf(20) < item.xOf(1000) && item.xOf(1000) < item.xOf(20000))
            item.bands = Array(30).fill(-12)
            verify(!item.measured)
        }
    }
}
