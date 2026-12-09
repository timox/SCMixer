.pragma library

function formatValue(value, unit, step) {
    if (value === undefined || value === null || isNaN(value))
        return "";
    var digits = step >= 1 ? 0 : (Math.abs(value) >= 100 ? 0 : (Math.abs(value) >= 10 ? 1 : 2));
    var s = Number(value).toFixed(digits);
    if (unit === "Hz" && Math.abs(value) >= 1000)
        return (value / 1000).toFixed(Math.abs(value) >= 10000 ? 1 : 2) + " kHz";
    return unit ? s + " " + unit : s;
}

function formatBalance(value) {
    var percent = Math.round((value * 2 - 1) * 100);
    return percent < 0 ? "Gauche " + (-percent) + " %"
         : percent > 0 ? "Droite " + percent + " %" : "Centre";
}
