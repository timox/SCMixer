.pragma library

// Geometry is computed from execution order and port membership, never from presentation kinds.
function project(snapshot, level, folded, metrics) {
    const {padding, rowGap, railGap, badge, nodeWidth, nodeHeight, detailWidth, titleWidth} = metrics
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
    function layoutGroup(group, x, y, depth, isRoot) {
        const all = members(group)
        const leaf = group.children.length > 0 && group.children.every(id => nodes.has(id))
        const receiver = terminal.has(group.id)
        const isFolded = folded[group.id] ?? (compact && leaf && !receiver)
        const summaryCard = compact && isFolded
        const organization = compact && !isFolded && group.children.length > 0 && group.children.every(id=>groups.has(id))
        const local = (locals.get(group.id) || []).slice().sort((a,b) =>
            (b.readers.length + b.writers.length) - (a.readers.length + a.writers.length))
        const headerBuses = local.filter(b => b === local[0] || !b.readers.length || !b.writers.length)
        const title = Math.min(titleWidth, metrics.groupTextWidth(group) + badge * 2 + padding * 2)
        const frame = {id:group.id, group:group, x:x, y:y, depth:depth, root:isRoot,
            folded:isFolded, count:all.length, headerBuses:headerBuses, titleWidth:title,
            summaryCard:summaryCard, organization:organization, role:all[0]?.hints?.kind || "group"}
        frameById.set(frame.id,frame)
        frames.push(frame)
        const portsBelow = terminal.has(group.id) && !isFolded
        const headerWidth = isRoot ? padding : title + (portsBelow ? 0 : headerBuses.reduce((sum,b)=>sum+metrics.busTextWidth(b)+badge+padding,0))
        let right = x + headerWidth + padding
        let cursor = y + (isRoot ? padding : header)
        const start = x + padding
        const titleEnd = x + headerWidth
        if (isFolded) {
            const firstBadge = summaryCard ? start + badge : titleEnd
            all.forEach((node,i) => {
                const tile = {id:node.id, node:node, compact:true, parent:group.id,
                    x:firstBadge+i*(badge+padding/2), y:summaryCard ? y+header*2 : y+(header-badge)/2, w:badge, h:badge}
                positions.set(node.id,tile)
                tiles.push(tile)
                right = tile.x + tile.w + padding
            })
            frame.countX = right
            right += metrics.countTextWidth(all.length) + padding
            cursor = y + header*(summaryCard ? 3 : 1)
            if (summaryCard) {
                frame.metaWidth=metrics.groupIdWidth(group)+padding
                right=Math.max(right,start+frame.metaWidth+headerBuses.reduce((sum,b)=>sum+metrics.busTextWidth(b)+badge+padding,0),
                    x+titleWidth+padding)
                frame.titleWidth=right-x
            }
        } else {
            if (organization) cursor=y+(isRoot ? header : 0)
            let run = []
            function placeRow() {
                if (!run.length) return
                if (compact && receiver) {
                    // Nest reader elbows by bus address; execution order stays in the navigation tree.
                    const incoming = id => Math.max(-1,...shared.filter(b=>b.readers.includes(id)).map(b=>b.first))
                    run.sort((a,b)=>incoming(b.id)-incoming(a.id))
                }
                const row = new Set(run.map(n => n.id))
                const secondary = local.filter(b => b !== local[0] && b.writers.some(id => row.has(id))
                        && b.readers.some(id => row.has(id)))
                let column = 0
                for (const node of run) {
                    const index = secondary.findIndex(b => b.writers.includes(node.id)
                        && !local[0]?.writers.includes(node.id))
                    const lane = index + 1
                    const vertical = terminal.has(group.id)
                    const tile = {id:node.id, node:node, compact:false, parent:group.id, readerCard:compact && vertical,
                        x:start+(vertical ? 0 : column)*(w+padding),
                        y:cursor+lane*(h+rowGap+header)-(lane ? header : 0)+(vertical ? column*(h+rowGap+header) : 0),
                        w:compact && vertical ? Math.max(detailWidth,metrics.nodePortsWidth(node)+badge+padding*2) : w,
                        h:compact && vertical ? h+padding : h}
                    positions.set(node.id,tile)
                    tiles.push(tile)
                    right = Math.max(right,tile.x+tile.w+padding)
                    column++
                }
                secondary.forEach((b,index) => {
                    const first = b.writers.map(id=>positions.get(id)).find(t => t && row.has(t.id))
                    labels.push({bus:b, x:first.x, y:cursor+(index+1)*(h+rowGap+header)+h-header,
                        width:Math.max(nodeWidth,titleWidth), branch:true})
                    right = Math.max(right,first.x+titleWidth+padding)
                })
                cursor += h + secondary.length*(h+rowGap+header) + rowGap
                if (portsBelow) cursor += (run.length-1)*(h+rowGap+header)+header
                run = []
            }
            for (const id of group.children) {
                if (nodes.has(id)) { run.push(nodes.get(id)); continue }
                if (!groups.has(id)) continue
                placeRow()
                const child = layoutGroup(groups.get(id),organization ? x : start,cursor,depth+1,false)
                right = Math.max(right, child.x+child.w+padding)
                cursor = child.y+child.h+(compact ? rowGap+padding : rowGap)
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
            for (const tile of tiles.filter(t=>t.parent === frame.id)) { tile.x+=delta; tile.y+=dy }
            for (const item of labels.filter(l=>locals.get(frame.id)?.includes(l.bus))) { item.x+=delta; item.y+=dy }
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
    for (const [parent,local] of locals) {
        for (const b of local) {
            const branch = labels.some(l => l.bus === b && l.branch)
            for (const e of edges.filter(e=>e.bus===b.id)) {
                const a=positions.get(e.from), c=positions.get(e.to)
                if (!a || !c || (a.parent===c.parent && a.compact && c.compact)) continue
                const x1=a.x+a.w, x2=c.x, y1=center(a), y2=center(c)
                if (e.feedback || x2 < x1) {
                    const below=Math.max(a.y+a.h,c.y+c.h)+rowGap/2
                    segment(b,[[x1,y1],[x1+padding/2,y1],[x1+padding/2,below],[x2-padding/2,below],[x2-padding/2,y2],[x2,y2]],a.id,"feedback",branch)
                } else {
                    const bend = y2<y1 ? x2-padding/2 : x1+padding/2
                    segment(b,[[x1,y1],[bend,y1],[bend,y2],[x2,y2]],a.id,branch && y2<y1 ? "return" : "local",branch)
                }
            }
            const frame=frameById.get(parent)
            if (frame && frame.headerBuses.includes(b)) {
                const slot = frame.headerBuses.indexOf(b)
                const previous=frame.headerBuses.slice(0,slot).reduce((s,p)=>s+metrics.busTextWidth(p)+badge+padding,0)
                const endpoint=terminal.has(parent) && !frame.folded && positions.get(b.writers[0] || b.readers[0])
                if (endpoint?.readerCard && b.hardwareOutput) {
                    labels.push({bus:b,x:endpoint.x+endpoint.w+padding,y:center(endpoint)-header/2,
                        width:metrics.busTextWidth(b)+badge+padding,hardware:true})
                } else if (!endpoint?.readerCard) labels.push({bus:b,x:endpoint ? endpoint.x : frame.x+(frame.summaryCard ? padding+frame.metaWidth : frame.titleWidth)+previous,
                    y:endpoint ? endpoint.y+endpoint.h : frame.y+(frame.summaryCard ? header : 0),width:metrics.busTextWidth(b)+badge+padding})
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
    return {frames:frames, tiles:tiles, strokes:strokes, labels:labels, pins:pins, width:width,
        height:Math.max(bottom,previousEnd, ...labels.map(l=>l.y+header))+padding}
}



