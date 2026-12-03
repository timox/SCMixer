.pragma library

function indexGraph(groups) {
    const byNode = new Map(), byBus = new Map();
    for (const target of groups) {
        for (const lane of target.lanes) {
            byBus.set(lane.id, { target, lane });
            for (const node of lane.nodes) byNode.set(node.id, { target, lane, node });
        }
    }
    return { byNode, byBus };
}

// Les rangs servent uniquement à dessiner de gauche à droite. Les connexions viennent de l'API.
function project(groups, links, tree, kind, id, busId) {
    const { byNode, byBus } = indexGraph(groups);
    const parents = new Map((tree?.nodes || []).map(n => [String(n.nodeId), String(n.parentId)]));
    function inGroup(target) {
        let group = String(target.groupId);
        while (group !== id && parents.has(group)) group = parents.get(group);
        return group === id;
    }
    const target = kind === "synth" ? byNode.get(id)?.target
                 : kind === "target" ? groups.find(g => g.id === id)
                 : kind === "bus" ? byBus.get(id)?.target : null;
    const valid = links.filter(e => byNode.has(e.from) && byNode.has(e.to));
    const edges = busId ? valid.filter(e => e.busId === busId) : valid;
    const used = new Set();
    for (const edge of edges) {
        used.add(edge.from);
        used.add(edge.to);
    }
    const cells = new Map(), keys = new Map(), paths = new Map();
    for (const g of groups) {
        const expand = busId || (kind === "group" && inGroup(g)) || (kind === "synth" && target === g);
        if (!expand) {
            const output = g.id === "master" || g.id === "cue";
            cells.set(g.id, { id: g.id, label: g.label, detail: "Bus " + g.lanes.map(l => busRange(l)).join(" / "),
                kind: "target", role: output ? "output" : "source", g });
        }
        for (const lane of g.lanes) {
            for (const n of lane.nodes) {
                if (busId && !used.has(n.id)) continue;
                keys.set(n.id, expand ? n.id : g.id);
                if (expand) cells.set(n.id, { id: n.id, label: n.label, detail: n.synthDef,
                    kind: "synth", role: nodeRole(n), stage: n.stage, g });
            }
        }
    }
    for (const e of edges) {
        const from = keys.get(e.from), to = keys.get(e.to);
        if (from && to && from !== to)
            paths.set(JSON.stringify([from,to,e.busId]), { from, to, bus: e.busId, busLabel: byBus.get(e.busId)?.lane.label || "Bus " + e.busId });
    }
    const wires = Array.from(paths.values());
    const successors = new Map(), degree = new Map();
    for (const cell of cells.values()) {
        cell.column = 0;
        successors.set(cell.id, []);
        degree.set(cell.id, 0);
    }
    for (const wire of wires) {
        successors.get(wire.from).push(wire.to);
        degree.set(wire.to, degree.get(wire.to) + 1);
    }
    const queue = Array.from(cells.keys()).filter(key => degree.get(key) === 0);
    for (let i = 0; i < queue.length; ++i) {
        const cell = cells.get(queue[i]);
        for (const to of successors.get(cell.id)) {
            cells.get(to).column = Math.max(cells.get(to).column, cell.column + 1);
            degree.set(to, degree.get(to) - 1);
            if (degree.get(to) === 0) queue.push(to);
        }
    }
    const frames = new Map(), heights = [0, 0];
    const byTarget = new Map();
    for (const cell of cells.values()) {
        if (!byTarget.has(cell.g.id)) byTarget.set(cell.g.id, []);
        byTarget.get(cell.g.id).push(cell);
    }
    for (const [targetId, chain] of byTarget) {
        const side = targetId === "master" || targetId === "cue" ? 1 : 0;
        const rows = new Map();
        let height = 1;
        for (const cell of chain) {
            if (cell.kind === "target" && side) cell.column = Math.max(1,cell.column);
            const row = Math.max(rows.get(cell.column) || 0, cell.role === "vst" ? 1 : 0);
            rows.set(cell.column, row + 1);
            height = Math.max(height, row + 1);
            cell.row = heights[side] + row;
            const key = String(cell.g.groupId ?? cell.g.id);
            if (!frames.has(key)) frames.set(key, { id: key, known: cell.g.groupId !== undefined,
                left: cell.column, right: cell.column, top: cell.row, bottom: cell.row, labels: [] });
            const frame = frames.get(key);
            frame.left = Math.min(frame.left, cell.column);
            frame.right = Math.max(frame.right, cell.column);
            frame.top = Math.min(frame.top, cell.row);
            frame.bottom = Math.max(frame.bottom, cell.row);
            if (!frame.labels.includes(cell.g.label)) frame.labels.push(cell.g.label);
        }
        heights[side] += height;
    }
    const rank = new Map();
    for (const wire of wires) {
        wire.writer = cells.get(wire.from);
        wire.reader = cells.get(wire.to);
        // Étaler les pastilles quand plusieurs départs se croisent sur le chemin d'une somme.
        const pair = [wire.writer.column,wire.reader.column,wire.writer.row + wire.reader.row].join("/");
        wire.bundleIndex = rank.get(pair) || 0;
        rank.set(pair, wire.bundleIndex + 1);
    }
    return { target, cells: Array.from(cells.values()), wires, frames: Array.from(frames.values()),
        columns: Math.max(1, ...Array.from(cells.values(),c => c.column + 1)), rows: Math.max(1,...heights) };
}

function busRange(lane) {
    const first = Number(lane.id);
    return Number.isInteger(first) && lane.width > 1 ? lane.id + "–" + (first + lane.width - 1) : lane.id;
}
function nodeRole(node) {
    if (node?.kind === "vst3") return "vst";
    return node?.stage === "vstReturn" || node?.synthDef === "mx_vst3_return_2" ? "merge" : "synth";
}


