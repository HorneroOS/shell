.pragma library

function findPopoutAnchor(barSet, name) {
    const bars = barSet ? barSet.bars : null;
    if (!bars)
        return null;

    const targetMap = {
        "activewindow": "activeWindow",
        "clock": "clock",
        "weather": "weather",
        "mode": "modeIndicator",
        "resources": "resources"
    };
    const statusNames = ["network", "ethernet", "bluetooth", "audio", "battery", "kblayout", "lockstatus"];
    const isStatus = statusNames.indexOf(name) >= 0;
    const targetId = targetMap[name] || "";
    let fallbackOwner = null;
    let fallbackAnchor = null;

    for (let bi = 0; bi < bars.length; bi++) {
        const bw = bars[bi];
        if (!bw)
            continue;
        let barItem = null;
        const bwChildren = bw.children;
        for (let ci = 0; bwChildren && ci < bwChildren.length; ci++) {
            const ch = bwChildren[ci];
            if (ch && ch.item && ch.item.surfaceOwner !== undefined && typeof ch.item.allGroups === "function") {
                barItem = ch.item;
                break;
            }
        }
        if (!barItem)
            continue;
        if (!fallbackOwner && bw.visible) {
            fallbackOwner = barItem.surfaceOwner;
            fallbackAnchor = barItem.visualItem || bw;
        }
        const groups = barItem.allGroups();
        for (let gi = 0; groups && gi < groups.length; gi++) {
            const g = groups[gi];
            const children = g && g.layout ? g.layout.children : null;
            for (let li = 0; children && li < children.length; li++) {
                const loader = children[li];
                if (!loader)
                    continue;
                if (isStatus && loader.id === "statusIcons" && loader.item) {
                    const grid = loader.item.items;
                    const triggers = grid ? grid.children : null;
                    for (let ti = 0; triggers && ti < triggers.length; ti++) {
                        const trigger = triggers[ti];
                        if (trigger && trigger.name === name && trigger.visible)
                            return { anchor: trigger, owner: barItem.surfaceOwner };
                    }
                    if (bw.visible && loader.visible) {
                        fallbackAnchor = loader.item;
                        fallbackOwner = barItem.surfaceOwner;
                    }
                } else if (targetId !== "" && loader.id === targetId && loader.item) {
                    if (loader.visible)
                        return { anchor: loader.item, owner: barItem.surfaceOwner };
                    if (bw.visible && !fallbackAnchor) {
                        fallbackAnchor = loader.item;
                        fallbackOwner = barItem.surfaceOwner;
                    }
                } else if (name === "battery" && loader.id === "battery" && loader.item && loader.visible) {
                    return { anchor: loader.item, owner: barItem.surfaceOwner };
                } else if (name === "kblayout" && loader.id === "kbLayout" && loader.item && loader.visible) {
                    return { anchor: loader.item, owner: barItem.surfaceOwner };
                }
            }
        }
    }
    if (fallbackAnchor && fallbackOwner)
        return { anchor: fallbackAnchor, owner: fallbackOwner };
    return null;
}
