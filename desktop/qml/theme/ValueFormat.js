.pragma library

// Nombres à la française (design system, Fondations) : virgule décimale, unité après une espace.
function decimal(value, digits) {
    return Number(value).toFixed(digits).replace(".", ",");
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
