import QtTest
import "../../qml/graphs/ResponseScale.js" as Scale

TestCase {
    name: "ResponseScale"
    function test_adjusted_data() {
        return [
            {tag: "neutre", values: [0], top: 6, bottom: -12},
            {tag: "coupure et bosse", values: [-24, 4], top: 12, bottom: -30},
            {tag: "pic", values: [14], top: 18, bottom: -12},
            {tag: "plancher", values: [-90], top: 6, bottom: -60}
        ]
    }
    function test_adjusted(data) {
        const points = data.values.map(db => ({db: db}))
        compare(Scale.bounds([{points: points}], "auto"), {top: data.top, bottom: data.bottom})
    }
    function test_fixedAndTicks() {
        compare(Scale.bounds([], "12"), {top: 12, bottom: -12})
        compare(Scale.bounds([], "24"), {top: 24, bottom: -24})
        compare(Scale.bounds([], "wide"), {top: 6, bottom: -60})
        compare(Scale.ticks(6, -30, 12), [6, 0, -12, -24, -30])
    }
}
