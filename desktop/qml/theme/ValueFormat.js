.pragma library

// Nombres affichés (décision du 24 décembre 2026) : point décimal quelle que soit la langue du système, unité après
// une espace. Tout nombre affiché passe par ces fonctions, jamais par Qt.locale().
function decimal(value, digits) {
    return Number(value).toFixed(digits);
}

function formatValue(value, unit, step) {
    if (value === undefined || value === null || isNaN(value))
        return "";
    var digits = step >= 1 ? 0 : (Math.abs(value) >= 100 ? 0 : (Math.abs(value) >= 10 ? 1 : 2));
    var s = decimal(value, digits);
    if (unit === "Hz" && Math.abs(value) >= 1000)
        return decimal(value / 1000, Math.abs(value) >= 10000 ? 1 : 2) + " kHz";
    return unit ? s + " " + unit : s;
}

function formatBalance(value) {
    var percent = Math.round((value * 2 - 1) * 100);
    return percent < 0 ? "Gauche " + (-percent) + " %"
         : percent > 0 ? "Droite " + percent + " %" : "Centre";
}

// Fréquence saisie : point décimal, suffixe k ou kHz (×1000), Hz facultatif. Une virgule tapée, fréquente au pavé
// numérique français, est comprise comme un point. « 1.5k » = 1500 ; « 180 » = 180. Rend NaN si le texte n'est pas une fréquence.
function parseHz(text) {
    var t = String(text).trim().toLowerCase().replace(/\s+/g, "").replace(",", ".");
    var m = /^(\d+(?:\.\d+)?|\.\d+)(k(?:hz)?|hz)?$/.exec(t);
    if (!m)
        return NaN;
    return Number(m[1]) * (m[2] && m[2][0] === "k" ? 1000 : 1);
}

// Liste de coupures : séparées par « ; » ou par des espaces (une virgule tapée est décimale).
// « 180 ; 1.5k » = [180, 1500]. Un élément illisible donne NaN à sa place.
function parseCuts(text) {
    var t = String(text).trim();
    if (!t)
        return [];
    // Un élément vide (« 180;;3200 », « 180; ») est illisible : NaN.
    return t.split(/\s*;\s*|\s+(?![kK]|[hH][zZ])/).map(parseHz);
}
