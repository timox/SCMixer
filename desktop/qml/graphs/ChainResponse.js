.pragma library
.import "../controls/Contract.js" as Contract

function filterStage(parameters, slot, settings, variant) {
    var value = settings || ({});
    var model = Contract.synthDef(Contract.stage(parameters, "source", slot), value.model);
    return Contract.withField(value, "response", !variant && model ? model.response : null);
}

function sourceFilters(parameters, hp, lp, curves, sampleRate, points, variants) {
    var highPass = filterStage(parameters, "hp", hp, variants.hp);
    var lowPass = filterStage(parameters, "lp", lp, variants.lp);
    var rows = curves && sampleRate > 0 ? curves.filterResponse(highPass, lowPass, sampleRate, points) : [];
    var unknown = [];
    var approximate = [];
    function classify(stage, key, variant) {
        if (!stage.enabled || stage.inserted === false || rows.length === 0)
            return;
        if (typeof rows[0][key] !== "number")
            unknown.push(variant ? variant.name : stage.model);
        else if (stage.response && stage.response.approximate === true)
            approximate.push(stage.model);
    }
    classify(highPass, "hpDb", variants.hp);
    classify(lowPass, "lpDb", variants.lp);
    return { rows: rows, hp: highPass, lp: lowPass, unknown: unknown, approximate: approximate };
}

function filterNotice(filters) {
    if (filters.unknown.length > 0)
        return qsTr("Réponse indisponible pour %1").arg(filters.unknown.join(", "));
    if (filters.approximate.length > 0)
        return qsTr("Réponse estimée pour %1").arg(filters.approximate.join(", "));
    return "";
}

function addDb(target, source, key) {
    if (!source || source.length === 0)
        return;
    for (var i = 0; i < target.length; ++i)
        target[i].db = Math.max(-120, target[i].db + source[i][key]);
}

function frequencyResponse(processing, parameters, isSource, curves, sampleRate, points, overrides, variants) {
    if (!curves || sampleRate <= 0)
        return { mid: [], side: [], notice: "" };

    var value = {};
    for (var stage in processing)
        value[stage] = processing[stage];
    for (var changedStage in overrides)
        value[changedStage] = overrides[changedStage];

    var filters = isSource ? sourceFilters(parameters, value.hp, value.lp, curves, sampleRate, points, variants) : null;
    if (filters && filters.unknown.length > 0)
        return { mid: [], side: [], notice: filterNotice(filters) };
    var eq = curves.eqResponse(value.eq || ({}), sampleRate, points);
    var mid = [];
    for (var i = 0; i < eq.length; ++i)
        mid.push({ hz: eq[i].hz, db: 0 });

    if (isSource) {
        addDb(mid, filters.rows, "db");
        addDb(mid, eq, "db");
        if (value.bandCompressor && value.bandCompressor.crossover)
            addDb(mid, curves.crossoverResponse(value.bandCompressor.crossover, sampleRate, points), "sum");
        return { mid: mid, side: [], notice: filterNotice(filters) };
    }

    addDb(mid, eq, "db");
    if (value.infraHpf)
        addDb(mid, curves.highPassResponse(value.infraHpf, sampleRate, points), "db");
    var side = mid.map(function (point) { return { hz: point.hz, db: point.db }; });
    if (value.sideHpf)
        addDb(side, curves.highPassResponse(value.sideHpf, sampleRate, points), "db");
    return { mid: mid, side: side, notice: "" };
}
