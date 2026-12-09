.pragma library

// Affectations de la maquette 6 révisée, pilote TimoxVasio à 256 canaux.
function source(id, name, pairs) {
    const inputs = pairs.map(([first, label], index) => {
        const defaultName = "Entrées " + first + "–" + (first + 1)
        return {id: id + ".in" + (index + 1), first: first, width: 2,
                name: label || "", defaultName: defaultName, displayName: label || defaultName}
    })
    return {id: id, name: name, displayName: name, defaultName: name,
            inputs: inputs, firstChannel: inputs[0].first, width: inputs.length * 2}
}

function sources() {
    return [source("src-1", "mixxx", [[1], [3], [5], [7]]),
            source("src-2", "renoise910", [[9]]),
            source("src-3", "vlc", [[15]]),
            source("src-4", "firefoxwasapi", [[17]]),
            source("src-11", "traktor", [[20, "d1"], [22, "d2"]])]
}
