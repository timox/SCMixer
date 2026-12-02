.pragma library
// Palette et typographie de l'interface (direction Ardoise, docs/maquettes/directions/index.html).

var bg = "#171e25";
var panel = "#212b35";
var panel2 = "#303e4b";
var line = "#43525f";
var text = "#d3dee6";
var dim = "#a4b2be";
var title = "#c3d0db";
var accent = "#99c3cb";
var sourceStrip = '#26333e';
var outputStrip = '#293741';
var fontPanelTitle = 17;
var fontTab = 14;
var dspHighlight = "#ffc46b";
var dspHighlightBg = "#392e20";
var ok = "#6cc08b";
var warn = "#e0b354";
var mute = "#d9645a";
var meterBg = "#0f1114";

// Couleurs des bandes (graphes et en-têtes de colonne), de l'aperçu de glissement et des compresseurs.
var bandLow = "#d9845a";
var bandMid = "#6cc08b";
var bandHigh = "#5aa9e6";
var preview = "#ffffff";
var dynamics = warn;

// Repères de navigation partagés par les menus et les en-têtes de panneau.
var mixage = { label: "Mixage", color: "#92b0bc" };
var traitements = { label: "Traitements", color: "#afa4c2" };
var mesures = { label: "Mesures", color: "#94b2a5" };
var session = { label: "Session", color: "#bca78e" };
var diagnostic = { label: "Diagnostic", color: "#a3adba" };

var fontSmall = 12;
var fontNormal = 13;
var fontTitle = 15;

// Cellule de potentiomètre : largeur et diamètre du disque.
var cellWidth = 108;
var dialSize = 52;
var cellWidthDense = 96;
var dialSizeDense = 44;

// Texte d'une valeur avec son unité : précision selon l'ordre de grandeur.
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
