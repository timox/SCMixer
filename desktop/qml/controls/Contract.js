.pragma library
// Lecture des réponses de l'API telles quelles (aucune traduction de champ).

// Descripteur d'un champ dans le catalogue GET /api/parameters : stage peut être "bandCompressor/low".
function outputChannelsLabel(channels, name) {
    const first = channels?.[name];
    return first ? qsTr("sorties %1/%2").arg(first).arg(first + 1) : "";
}

function mixStage(stages) {
    return Object.keys(stages || {}).find(key => stages[key].ui?.mixControls) || "";
}

function stripSections(stages) {
    const groups = [];
    for (const [stage, descriptor] of Object.entries(stages || {})) {
        const section = descriptor.ui?.strip;
        if (!section) continue;
        let group = groups.find(item => item.key === section.key);
        if (!group) {
            group = {key: section.key, title: section.title, order: section.order, fields: []};
            groups.push(group);
        }
        group.fields.push(...section.fields.map(key => [stage, key]));
    }
    return groups.sort((a, b) => a.order - b.order);
}

function field(parameters, scope, stage, key) {
    if (!parameters || !parameters[scope])
        return null;
    var parts = stage.split("/");
    var node = parameters[scope][parts[0]];
    if (node && parts.length > 1)
        node = node[parts[1]];
    if (!node || !node.fields)
        return null;
    for (var i = 0; i < node.fields.length; ++i)
        if (node.fields[i].key === key)
            return node.fields[i];
    return null;
}

function stage(parameters, scope, name) {
    if (!parameters || !parameters[scope])
        return { fields: [] };
    var parts = name.split("/");
    var node = parameters[scope][parts[0]];
    if (node && parts.length > 1)
        node = node[parts[1]];
    return node && node.fields ? node : { fields: [] };
}

function synthDef(descriptor, id) {
    var models = descriptor.synthDefs || [];
    return models.find(function (model) { return model.id === id; }) || null;
}

// Copie de l'objet confirmé d'un étage avec un champ modifié : corps complet attendu par PUT.
function withField(value, key, v) {
    var body = {};
    for (var k in value)
        body[k] = value[k];
    body[key] = v;
    return body;
}

// Le champ s'applique-t-il ? appliesTo du descripteur : largeur de la source (context.width) et modèle
// de l'étage (value.model).
function applies(descriptor, value, context) {
    var a = descriptor.appliesTo;
    if (!a)
        return true;
    if (a.width && context) {
        var w = context.width;
        if (w !== undefined && ((a.width.min !== undefined && w < a.width.min) || (a.width.max !== undefined && w > a.width.max)))
            return false;
    }
    if (a.enabledBy && !value?.[a.enabledBy]) return false;
    if (a.model && value && a.model.indexOf(value.model) < 0)
        return false;
    return true;
}

// Grandeur jouée par le moteur, selon la conversion `display` publiée par l'API pour ce champ ;
// null si le champ n'en déclare pas. stageValue : objet confirmé de l'étage (champs de référence).
function played(descriptor, stageValue, v) {
    var d = descriptor ? descriptor.display : null;
    if (!d || !stageValue)
        return null;
    if (d.kind === "linexp") {
        var lo = Number(stageValue[d.minField]), hi = Number(stageValue[d.maxField]);
        return { value: lo * Math.pow(hi / lo, v), unit: d.unit };
    }
    if (d.kind === "bipolar")
        return { value: (v * 2 - 1) * Number(d.rangeField ? stageValue[d.rangeField] : d.range), unit: d.unit };
    // db : amplitude en décibels, 20 log10(v), zéro à moins l'infini (audit G-04).
    if (d.kind === "db")
        return { value: v > 0 ? 20 * Math.log10(v) : -Infinity, unit: d.unit };
    // crossfade : XFade2, -1 (direct seul) à 1 (traité seul), lu en pourcentage de signal traité.
    if (d.kind === "crossfade")
        return { value: (v + 1) * 50, unit: d.unit };
    return null;
}

function stored(descriptor, stageValue, v) {
    var d = descriptor.display;
    if (d && d.kind === "linexp") {
        var lo = Number(stageValue[d.minField]), hi = Number(stageValue[d.maxField]);
        return Math.log(v / lo) / Math.log(hi / lo);
    }
    if (d && d.kind === "bipolar") {
        var range = Number(d.rangeField ? stageValue[d.rangeField] : d.range);
        return range > 0 ? (v / range + 1) / 2 : NaN;
    }
    if (d && d.kind === "db")
        return v === -Infinity ? 0 : Math.pow(10, v / 20);
    if (d && d.kind === "crossfade")
        return v / 50 - 1;
    return v;
}

// L'étage agit-il ? state publié par le catalogue (champ et valeur active) ; absent : toujours actif.
function active(stageDescriptor, value, unavailable = []) {
    if (value && (value.inserted === false || unavailable.indexOf(value.model) >= 0))
        return false;
    var s = stageDescriptor ? stageDescriptor.state : null;
    if (!s || !value)
        return true;
    return value[s.field] === s.active;
}

function activationLabel(active, inserted) {
    if (inserted === false) return qsTr("Non inséré");
    return active ? qsTr("Actif") : qsTr("Contourné");
}

function inputRange(input) {
    return input.width === 1 ? String(input.first) : input.first + "–" + (input.first + input.width - 1)
}

function inputSummary(inputs, names) {
    if (!inputs || !inputs.length) return ""
    if (names) return inputs.map(p => inputRange(p) + " " + p.displayName).join(" · ")
    const contiguous = inputs.every((p, i) => !i || p.first === inputs[i-1].first + inputs[i-1].width)
    const last = inputs[inputs.length - 1]
    const range = contiguous && inputs.length > 1 ? inputs[0].first + "–" + (last.first + last.width - 1)
                                                 : inputs.map(inputRange).join(", ")
    const pairs = inputs.filter(p => p.width === 2).length
    return (pairs > 1 ? qsTr("%1 paires · ").arg(pairs) : "") + qsTr("Entrées %1").arg(range)
}
