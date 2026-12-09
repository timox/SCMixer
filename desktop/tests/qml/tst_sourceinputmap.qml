import QtTest
import "../../qml/panels/SourceInputMap.js" as InputMap

TestCase {
    name: "SourceInputMap"

    function test_noSourcesAndPartialLastRow() {
        const map = InputMap.build(35, [], [], "any")
        compare(map.rows, [{first: 1, width: 32, bars: []}, {first: 33, width: 3, bars: []}])
        compare(map.freeRanges, [{first: 1, width: 35, proposal: {first: 1, width: 2}}])
        compare(map.pairCount, 17)
        compare(map.channels[34].proposal, {first: 34, width: 2})
        compare(InputMap.build(0, [], [], "any").rows, [])
    }

    function test_evenPairStartsAndFreeRanges() {
        const mine = [{first: 17, width: 2, name: "d0"}, {first: 20, width: 2, name: "d1"},
                      {first: 22, width: 2, name: "d2"}]
        const map = InputMap.build(256, mine, [], "any")
        compare(map.rows.length, 8)
        compare(map.rows[0].bars.map(b => [b.first, b.width, b.label]), [[17, 2, "d0"], [20, 2, "d1"], [22, 2, "d2"]])
        compare(map.channels[20].ownIndex, 1)
        compare(map.freeRanges.map(r => [r.first, r.width, r.proposal.width]), [[1,16,2], [19,1,1], [24,233,2]])
        compare(map.pairCount, 124)
    }

    function test_groupBarsAcrossRowBoundaries() {
        const others = [31, 33, 35].map(first => ({first: first, width: 2, sourceName: "Renoise", sourceId: "a"}))
        others.push({first: 37, width: 1, sourceName: "Renoise", sourceId: "a"},
                    {first: 38, width: 1, sourceName: "Renoise", sourceId: "b"})
        const map = InputMap.build(38, [], others, "odd")
        const segments = map.rows[0].bars.concat(map.rows[1].bars)
        compare(segments.map(b => [b.first, b.width, b.fullFirst, b.fullWidth, b.starts]),
                [[31,2,31,7,[]], [33,5,31,7,[35,37]], [38,1,38,1,[]]])
        compare(segments.map(b => b.pairCount), [3,3,0])
        compare(map.channels[33].proposal, {first: 33, width: 2})
    }

    function test_partialSharingAndDraftOverlap() {
        const map = InputMap.build(8, [{first: 4, width: 2, displayName: "Batterie"}],
                                   [{first: 5, width: 2, sourceId: "m", sourceName: "Mixxx"}], "any")
        compare(map.rows[0].bars.map(b => [b.kind, b.first, b.width]),
                [["mine",4,1], ["shared",5,1], ["other",6,1]])
        compare(map.channels[4].owners, ["Mixxx"])
        compare(map.channels[4].label, "Batterie")
        compare(map.channels[5].proposal, null)
    }

    function test_alignmentAndLastMono() {
        const mine = [{first: 1, width: 1}, {first: 255, width: 1}]
        const map = InputMap.build(256, mine, [], "odd")
        compare(map.freeRanges[0].proposal, {first: 3, width: 2})
        compare(map.channels[1].proposal, {first: 2, width: 1})
        compare(map.channels[3].proposal, {first: 3, width: 2})
        compare(map.channels[255].proposal, {first: 256, width: 1})
        const stereo = InputMap.build(256, mine, [], "odd", false)
        compare(stereo.freeRanges[1].proposal, null)
        compare(stereo.channels[255].proposal, null)
    }
}
