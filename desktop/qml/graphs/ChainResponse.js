.pragma library
.import "../controls/Contract.js" as Contract

function stageFor(stages, field, value) {
    return Object.keys(stages || {}).find(key => stages[key].ui?.[field] === value) || "";
}

function filterStage(parameters, slot, settings, variant) {
    var value = settings || ({});
    var model = Contract.synthDef(Contract.stage(parameters, "source", slot), value.model);
    return Contract.withField(value, "response", !variant && model ? model.response : null);
}

function sourceFilters(parameters, hp, lp, curves, sampleRate, points, variants, confirmedRows) {
    var highKey = stageFor(parameters.source, "filter", "highpass");
    var highPass = filterStage(parameters, highKey, hp, variants[highKey]);
    var lowKey = stageFor(parameters.source, "filter", "lowpass");
    var lowPass = filterStage(parameters, lowKey, lp, variants[lowKey]);
    var rows = confirmedRows !== undefined ? confirmedRows : curves && sampleRate > 0 ? curves.evaluate("filterResponse", [highPass, lowPass, sampleRate, points]) : [];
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
    classify(highPass, "hpDb", variants[highKey]);
    classify(lowPass, "lpDb", variants[lowKey]);
    return { rows: rows, hp: highPass, lp: lowPass, unknown: unknown, approximate: approximate };
}

function filterNotice(filters) {
    if (filters.unknown.length > 0)
        return qsTr("Réponse indisponible pour %1").arg(filters.unknown.join(", "));
    if (filters.approximate.length > 0)
        return qsTr("Réponse estimée pour %1").arg(filters.approximate.join(", "));
    return "";
}

function frequencyResponse(processing, parameters, isSource, curves, sampleRate, points, overrides, variants, confirmedRows) {
    const values = Object.assign({}, processing, overrides);
    const stages = (isSource ? parameters.source : parameters.output) || {};
    const rows = confirmedRows !== undefined ? confirmedRows : curves && sampleRate > 0
        ? curves.evaluate("chainResponse", [stages, values, variants, isSource, sampleRate, points]) : [];
    const hp = values[stageFor(stages, "filter", "highpass")];
    const lp = values[stageFor(stages, "filter", "lowpass")];
    const filters = isSource ? sourceFilters(parameters, hp, lp, null, sampleRate, points, variants, rows) : null;
    return {
        mid: rows.length && Number.isFinite(rows[0].db) ? rows : [],
        side: rows.length && Number.isFinite(rows[0].sideDb) ? rows.map(row => ({hz:row.hz, db:row.sideDb})) : [],
        notice: filters ? filterNotice(filters) : ""
    };
}
