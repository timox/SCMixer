.pragma library

// Geometry is computed from execution order and port membership, never from presentation kinds.
function project(snapshot, level, folded, metrics, cardGap = 0) {
    const {padding, rowGap, railGap, badge, nodeWidth, nodeHeight, detailWidth} = metrics
    const frames = [], tiles = [], strokes = [], labels = [], pins = []
    const groups = new Map((snapshot.groups || []).map(group => [group.id, group]))
    const nodes = new Map((snapshot.nodes || []).map(node => [node.id, node]))
    const positions = new Map(), descendants = new Map(), frameById = new Map()
    const buses = snapshot.buses || [], edges = snapshot.edges || []
    const locals = new Map(), shared = [], terminal = new Set()
    const header = badge + padding
    const compact = level === 0, detailed = level === 2
    const w = detailed ? detailWidth : nodeWidth
    const h = detailed ? nodeHeight * 2 : nodeHeight
    function members(group) {
        if (descendants.has(group.id)) return descendants.get(group.id)
        const result = []
        descendants.set(group.id, result)
        for (const id of group.children) {
            if (nodes.has(id)) result.push(nodes.get(id))
            if (groups.has(id)) result.push(...members(groups.get(id)))
        }
        return result
    }
    for (const b of buses) {
        const parents = new Set([...b.writers,...b.readers].map(id => nodes.get(id)?.parent).filter(Boolean))
        // Many in-place processors writing back in sequence form a single horizontal rail.
        const additive = b.writers.filter(id => !b.readers.includes(id)).length > 1
        if (parents.size !== 1 || additive) { shared.push(b); continue }
        const parent = [...parents][0]
        if (!locals.has(parent)) locals.set(parent, [])
        locals.get(parent).push(b)
    }
    for (const group of groups.values()) {
        const ids = new Set(group.children)
        const incoming = shared.some(b => b.readers.some(id => ids.has(id)))
        const outgoing = shared.some(b => b.writers.some(id => ids.has(id)))
        if (incoming && !outgoing && group.children.every(id => nodes.has(id))) terminal.add(group.id)
    }
    function nodeWidthFor(node) {
        const measured = detailed ? metrics.nodeDetailWidth?.(node) : metrics.nodeTitleWidth?.(node)
        return Math.max(w, (measured || 0) + badge + padding * 3)
    }
    // Sibling chains may omit stages. Shared column keys impose minimum offsets, while
    // execution order remains authoritative when keys are repeated or contradictory.
    const columns = new Map()
    if (!compact) {
        const peers = new Map()
        for (const group of groups.values()) {
            if (terminal.has(group.id) || !group.children.every(id => nodes.has(id))) continue
            if (!peers.has(group.parent)) peers.set(group.parent, [])
            peers.get(group.parent).push(group)
        }
        for (const siblings of peers.values()) {
            const offsets = new Map(), constraints = []
            for (const group of siblings) {
                let previous = null, distance = 0
                for (const id of group.children) {
                    const node = nodes.get(id), key = node.hints?.alignKey
                    if (key) {
                        offsets.set(key, Math.max(offsets.get(key) || 0, previous ? 0 : distance))
                        if (previous) constraints.push({from:previous, to:key, distance})
                        previous = key
                        distance = 0
                    }
                    distance += nodeWidthFor(node) + padding
                }
            }
            let changed = false
            for (let pass = 0; pass < offsets.size; pass++) {
                changed = false
                for (const edge of constraints) {
                    const min = offsets.get(edge.from) + edge.distance
                    if (min <= offsets.get(edge.to)) continue
                    offsets.set(edge.to, min)
                    changed = true
                }
                if (!changed) break
            }
            if (!changed) for (const group of siblings) columns.set(group.id, offsets)
        }
    }
    let cardGaps = 0
    function layoutGroup(group, x, y, depth, isRoot) {
        const all = members(group)
        const leaf = group.children.length > 0 && group.children.every(id => nodes.has(id))
        const receiver = terminal.has(group.id)
        const isFolded = folded[group.id] ?? (compact && leaf && !receiver)
        const summaryCard = compact && isFolded
        const organization = compact && !isFolded && group.children.length > 0 && group.children.every(id=>groups.has(id))
        const local = (locals.get(group.id) || []).slice().sort((a,b) =>
            (b.readers.length + b.writers.length) - (a.readers.length + a.writers.length))
        const title = metrics.groupTextWidth(group) + badge * 2 + padding * 3
        const frame = {id:group.id, group:group, x:x, y:y, depth:depth, root:isRoot,
            folded:isFolded, count:all.length, titleWidth:title,
            summaryCard:summaryCard, organization:organization, role:all[0]?.hints?.kind || "group"}
        frameById.set(frame.id,frame)
        frames.push(frame)
        let right = x + (isRoot ? padding : title) + padding
        let cursor = y + (isRoot ? padding : header)
        const start = x + padding
        // A folded ancestor owns the visible labels of all its hidden children.
        const hiddenNodes = isFolded ? new Set(all.map(n=>n.id)) : null
        const visibleLocal = isFolded ? buses.filter(b=>!shared.includes(b)
            && [...b.writers,...b.readers].some(id=>hiddenNodes.has(id))) : local
        let labelX = start + (summaryCard ? metrics.groupIdWidth(group)+padding : 0)
        for (const bus of visibleLocal) {
            const width=metrics.busTextWidth(bus)+badge+padding
            labels.push({bus, owner:group.id, x:labelX, y:cursor, width})
            labelX+=width
        }
        if (visibleLocal.length || summaryCard) {
            right=Math.max(right,labelX+padding)
            cursor+=header
        }
        if (isFolded) {
            const firstBadge = start
            all.forEach((node,i) => {
                const tile = {id:node.id, node:node, compact:true, parent:group.id,
                    x:firstBadge+i*(badge+padding/2), y:cursor+(header-badge)/2, w:badge, h:badge}
                positions.set(node.id,tile)
                tiles.push(tile)
            })
            frame.countX = firstBadge + all.length*(badge+padding/2) + padding/2
            frame.countY = cursor
            right = Math.max(right, frame.countX + metrics.countTextWidth(all.length) + padding)
            cursor += header
        } else {
            let run = []
            function placeRow() {
                if (!run.length) return
                const row = new Set(run.map(n => n.id))
                const secondary = receiver ? [] : local.filter(b => b !== local[0] && b.writers.some(id => row.has(id))
                        && b.readers.some(id => row.has(id)))
                let column = 0, nextX = start
                const offsets = columns.get(group.id)
                const hasLabels = run.some(n => offsets?.has(n.hints?.alignKey) && n.hints?.alignLabel)
                if (hasLabels) cursor += header
                for (const node of run) {
                    const index = secondary.findIndex(b => b.writers.includes(node.id)
                        && !local[0]?.writers.includes(node.id))
                    const lane = index + 1
                    const vertical = receiver
                    const aligned = offsets?.get(node.hints?.alignKey)
                    if (aligned !== undefined) nextX = Math.max(nextX, start + aligned)
                    const tileWidth = Math.max(nodeWidthFor(node),
                        compact && vertical ? Math.max(detailWidth, metrics.nodePortsWidth(node)+badge+padding*2) : 0)
                    const tile = {id:node.id, node:node, compact:false, parent:group.id, readerCard:compact && vertical,
                        columnLabel:aligned !== undefined ? node.hints?.alignLabel || "" : "",
                        columnLabelY:cursor-header,
                        x:vertical ? start : nextX,
                        y:cursor+lane*(h+rowGap+header)-(lane ? header : 0)+(vertical ? column*(h+rowGap+header) : 0),
                        w:tileWidth,
                        h:compact && vertical ? h+padding : h}
                    positions.set(node.id,tile)
                    tiles.push(tile)
                    right = Math.max(right,tile.x+tile.w+padding)
                    nextX+=tile.w+padding
                    column++
                }
                secondary.forEach((b,index) => {
                    const first = b.writers.map(id=>positions.get(id)).find(t => t && row.has(t.id))
                    const label = labels.find(l=>l.owner===group.id && l.bus===b)
                    label.x=first.x; label.y=cursor+(index+1)*(h+rowGap+header)+h-header
                    label.branch=true
                    right = Math.max(right,first.x+label.width+padding)
                })
                cursor += h + secondary.length*(h+rowGap+header) + rowGap
                if (receiver) cursor += (run.length-1)*(h+rowGap+header)+header
                run = []
            }
            for (const id of group.children) {
                if (nodes.has(id)) { run.push(nodes.get(id)); continue }
                if (!groups.has(id)) continue
                placeRow()
                const child = layoutGroup(groups.get(id),start,cursor,depth+1,false)
                right = Math.max(right, child.x+child.w+padding)
                cursor = child.y+child.h+(compact ? rowGap+padding : rowGap)
                if (child.summaryCard && id !== group.children[group.children.length - 1]) {
                    ++cardGaps
                    cursor += cardGap
                }
            }
            placeRow()
            if (!group.children.length) cursor += header
        }
        frame.w = right-x
        frame.h = cursor-y + (isFolded ? 0 : padding - (group.children.length ? rowGap : 0))
        return frame
    }
    let bottom = 0
    for (const g of groups.values()) {
        if (groups.has(g.parent)) continue
        const root = layoutGroup(g, padding,bottom+padding,0,true)
        bottom = root.y+root.h
    }
    const cards=frames.filter(f=>f.summaryCard && !terminal.has(f.id))
    const cardWidth=Math.max(0,...cards.map(f=>f.w))
    for (const frame of cards) {
        frame.w=cardWidth
        let child=frame
        for (let ancestor=frameById.get(frame.group.parent); ancestor; ancestor=frameById.get(ancestor.group.parent)) {
            ancestor.w=Math.max(ancestor.w,child.x+child.w+padding-ancestor.x)
            child=ancestor
        }
    }
    const ordinary = tiles.filter(t => !terminal.has(t.parent))
    const groupRight = frames.filter(f => !f.root && !terminal.has(f.id)).map(f => f.x+f.w)
    const producersRight = Math.max(padding,...groupRight,...ordinary.map(t=>t.x+t.w))
    const overviewGap = Math.max(railGap,(metrics.viewportWidth-producersRight-detailWidth)/4)
    const sharedStart = producersRight + (compact ? overviewGap : railGap/2)
    const labelSpacing = Math.max(railGap,...shared.map(b=>metrics.rangeTextWidth(b)+badge+padding))
    const readerStart = sharedStart + Math.max(0,shared.length-1)*labelSpacing + (compact ? overviewGap : railGap/2)
    if (shared.length) {
        let terminalBottom=0
        const relocatedAncestors=new Set()
        for (const frame of frames.filter(f=>terminal.has(f.id))) {
            const delta = readerStart - frame.x
            const input = shared.filter(b=>b.readers.some(id=>positions.get(id)?.parent===frame.id))
            const sendY = Math.max(0,...input.reduce((all,b)=>all.concat(b.writers),[]).map(id=>positions.get(id))
                .filter(Boolean).map(t=>t.y+t.h/2))
            const frameParent=frameById.get(frame.group.parent)
            const newY=Math.max(terminalBottom+rowGap,(frameParent?.y || 0)+header,sendY-header-h/2)
            const dy=newY-frame.y
            frame.y=newY
            frame.x = readerStart
            if (frame.countX !== undefined) frame.countX += delta
            if (frame.countY !== undefined) frame.countY += dy
            for (const tile of tiles.filter(t=>t.parent === frame.id)) { tile.x+=delta; tile.y+=dy }
            for (const item of labels.filter(l=>l.owner===frame.id)) { item.x+=delta; item.y+=dy }
            terminalBottom=frame.y+frame.h
            let child=frame
            for (let ancestor=frameById.get(frame.group.parent); ancestor; ancestor=frameById.get(ancestor.group.parent)) {
                relocatedAncestors.add(ancestor.id)
                ancestor.w = Math.max(ancestor.w,child.x+child.w+padding-ancestor.x)
                child=ancestor
            }
        }
        for (const frame of frames.slice().reverse().filter(f=>relocatedAncestors.has(f.id))) {
            const childBottom=frame.group.children.map(id=>{
                const child=frameById.get(id) || positions.get(id)
                return child ? child.y+child.h : frame.y+header
            })
            frame.h=Math.max(frame.y+header,...childBottom)+padding-frame.y
        }
        bottom=Math.max(0,...frames.map(f=>f.y+f.h))
    }
    function segment(bus, points, writer, role, branch) {
        const snapped = points.map(p=>[Math.round(p[0]),Math.round(p[1])])
        const distinct = snapped.filter((p,i) => !i || p[0] !== snapped[i-1][0] || p[1] !== snapped[i-1][1])
        if (distinct.length < 2) return
        const path = distinct.map((p,i)=>(i ? "L" : "M")+p.join(" ")).join(" ")
        strokes.push({bus:bus.id,writer:writer,role:role,branch:!!branch,points:distinct,path:path})
    }
    function pin(bus,x,y) {
        x=Math.round(x); y=Math.round(y)
        if (!pins.some(pin=>pin.bus === bus.id && pin.x === x && pin.y === y))
            pins.push({bus:bus.id,x:x,y:y})
    }
    const center = tile=>tile.y+tile.h/2
    // Draw only the producer/consumer pairs in the snapshot; adjacent nodes need not communicate.
    for (const local of locals.values()) {
        for (const b of local) {
            const branch = labels.some(l => l.bus === b && l.branch)
            for (const e of edges.filter(e=>e.bus===b.id)) {
                const a=positions.get(e.from), c=positions.get(e.to)
                if (!a || !c || (a.parent===c.parent && a.compact && c.compact)) continue
                const x1=a.x+a.w, x2=c.x, y1=center(a), y2=center(c)
                if (terminal.has(a.parent) && a.parent===c.parent && !a.compact) {
                    // Output processors execute vertically. Route outside the widest card on this stack.
                    const outerX=frameById.get(a.parent).x+frameById.get(a.parent).w-padding/2
                    segment(b,[[x1,y1],[outerX,y1],[outerX,y2],[c.x+c.w,y2]],a.id,e.feedback ? "feedback" : "local",branch)
                } else if (e.feedback || x2 < x1 || (y1===y2 && tiles.some(t=>t.x>=x1 && t.x<x2
                        && t.y<y1 && t.y+t.h>y1))) {
                    const below=Math.max(a.y+a.h,c.y+c.h)+rowGap/2
                    segment(b,[[x1,y1],[x1+padding/2,y1],[x1+padding/2,below],[x2-padding/2,below],[x2-padding/2,y2],[x2,y2]],a.id,e.feedback ? "feedback" : "local",branch)
                } else {
                    const bend = y2<y1 ? x2-padding/2 : x1+padding/2
                    segment(b,[[x1,y1],[bend,y1],[bend,y2],[x2,y2]],a.id,branch && y2<y1 ? "return" : "local",branch)
                }
            }
            if (!edges.some(e=>e.bus===b.id)) {
                for (const id of new Set([...b.readers,...b.writers])) {
                    const t=positions.get(id)
                    if (!t || t.compact) continue
                    const writer=b.writers.includes(id), px=writer ? t.x+t.w : t.x
                    const length=t.readerCard && b.hardwareOutput ? padding : padding/2
                    segment(b,[[px,center(t)],[px+(writer ? length : -length),center(t)]],writer ? id : "", "port",false)
                }
            }
        }
    }
    // A right-hand trunk stops higher than its left neighbour: its return can never cut another trunk.
    const readerY = b => Math.min(...b.readers.map(id=>positions.get(id)).filter(Boolean).map(center),Infinity)
    const ordered = shared.slice().sort((a,b)=>readerY(b)-readerY(a) || a.first-b.first)
    let previousEnd=0
    const detourBase = bottom + ordered.length*labelSpacing + rowGap
    for (let index=ordered.length-1;index>=0;index--) {
        const b=ordered[index], railX=sharedStart+index*labelSpacing
        const senders=b.writers.map(id=>positions.get(id)).filter(Boolean)
        const receivers=b.readers.map(id=>positions.get(id)).filter(Boolean)
        const top=padding+header
        const sends = senders.map(t=>{
            const frame=frameById.get(t.parent)
            const x=t.compact ? frame.x+frame.w : t.x+t.w, y=frame.summaryCard ? frame.y+frame.h/2 : center(t)
            const blocked = tiles.some(other=>other.id!==t.id && other.x>x && other.x<railX
                && other.y<=y && other.y+other.h>=y)
            const sendY=blocked ? t.y+t.h+rowGap/2 : y
            segment(b,[[x,y],[x+padding/2,y],[x+padding/2,sendY],[railX,sendY]],t.id,"send",false)
            pin(b,railX,sendY)
            return sendY
        })
        const firstReader=readerY(b)
        const shelf = Math.max(top+rowGap, ...sends,previousEnd+rowGap,
            Number.isFinite(firstReader) ? firstReader : 0)
        segment(b,[[railX,top],[railX,shelf]],"", "trunk",false)
        labels.push({bus:b,x:railX-labelSpacing/2,y:padding,width:labelSpacing,vertical:true})
        const gate=readerStart-padding+(index+1)*padding/(ordered.length+1)
        for (const t of receivers) {
            const y=center(t)
            const x=t.compact ? frameById.get(t.parent).x : t.x
            if (x > railX) {
                segment(b,[[railX,shelf],[gate,shelf],[gate,y],[x,y]],"", "reader",false)
            } else {
                const detour=Math.max(detourBase,shelf)+labelSpacing*(index+1)
                segment(b,[[railX,shelf],[gate,shelf],[gate,detour],[x-padding/2,detour],[x-padding/2,y],[x,y]],"", "reader",false)
                bottom=Math.max(bottom,detour+padding)
            }
            pin(b,railX,shelf)
        }
        previousEnd=shelf
    }
    const width=Math.max(padding,...frames.map(f=>f.x+f.w),...labels.map(l=>l.x+l.width))+padding
    const height = Math.max(bottom,previousEnd, ...labels.map(l=>l.y+header))+padding
    if (cardGaps && !cardGap && metrics.viewportHeight > height) {
        const extra = Math.floor((metrics.viewportHeight - height) / cardGaps)
        if (extra > 0) return project(snapshot, level, folded, metrics, extra)
    }
    return {frames, tiles, strokes, labels, pins, width, height}
}
