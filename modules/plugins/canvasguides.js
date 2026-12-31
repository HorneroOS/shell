.pragma library

// Pure geometry, snapping, alignment guide, collision, and WCAG contrast
// helpers for the HorneroOS Desktop Studio Canvas.
// Tested headless under Node (tests/test_desktop_studio_canvas.py) and
// imported directly by DesktopWidgetFrame.qml / PluginDesktopWidgets.qml.

var GRID = 8;
var SNAP_THRESHOLD = 8;
var STANDARD_GAP = 16;
var SAFE_MARGIN = 0;

function _num(value, fallback) {
    var n = Number(value);
    return isFinite(n) ? n : fallback;
}

function _clamp(value, lo, hi) {
    if (value < lo)
        return lo;
    if (value > hi)
        return hi;
    return value;
}

function _opts(options) {
    var o = options && typeof options === "object" ? options : {};
    var bypass = o.bypassSnap === true;
    var marginRaw = o.safeMargin !== undefined ? o.safeMargin : o.margin;
    return {
        bypassSnap: bypass,
        gridEnabled: !bypass && o.gridEnabled !== false,
        guidesEnabled: !bypass && o.guidesEnabled !== false,
        gridSize: Math.max(1, Math.round(_num(o.gridSize, GRID))),
        threshold: Math.max(0, _num(o.threshold, SNAP_THRESHOLD)),
        gap: Math.max(0, Math.round(_num(o.gap, STANDARD_GAP))),
        margin: Math.max(0, Math.round(_num(marginRaw, SAFE_MARGIN)))
    };
}

function snapValue(value, gridEnabled, gridSize) {
    var v = _num(value, 0);
    var g = Math.max(1, Math.round(_num(gridSize, GRID)));
    return gridEnabled ? Math.round(v / g) * g : Math.round(v);
}

function _cleanRect(r) {
    if (!r || typeof r !== "object")
        return null;
    var w = _num(r.width, 0);
    var h = _num(r.height, 0);
    if (w <= 0 || h <= 0)
        return null;
    return {
        id: r.id !== undefined ? String(r.id) : "",
        x: _num(r.x, 0),
        y: _num(r.y, 0),
        width: w,
        height: h
    };
}

function _cleanRects(list) {
    var out = [];
    if (!Array.isArray(list))
        return out;
    for (var i = 0; i < list.length; i++) {
        var r = _cleanRect(list[i]);
        if (r)
            out.push(r);
    }
    return out;
}

function _pickClosest(current, candidates, threshold) {
    var best = null;
    var bestDist = threshold + 0.0001;
    for (var i = 0; i < candidates.length; i++) {
        var c = candidates[i];
        var d = Math.abs(c.target - current);
        if (d <= threshold && d < bestDist) {
            bestDist = d;
            best = c;
        }
    }
    return best;
}

function _addGuideUnique(guides, guide) {
    for (var i = 0; i < guides.length; i++) {
        if (guides[i].axis === guide.axis && Math.abs(guides[i].pos - guide.pos) < 0.5)
            return;
    }
    guides.push(guide);
}

function _axisTargetsForRect(size, others, areaSize, margin, gap, axis) {
    var targets = [
        { target: margin, guidePos: margin, kind: "margin" },
        { target: areaSize - margin - size, guidePos: areaSize - margin, kind: "margin" },
        { target: (areaSize - size) / 2, guidePos: areaSize / 2, kind: "center" }
    ];
    for (var i = 0; i < others.length; i++) {
        var o = others[i];
        var oStart = axis === "v" ? o.x : o.y;
        var oSize = axis === "v" ? o.width : o.height;
        var oEnd = oStart + oSize;
        var oCenter = oStart + oSize / 2;
        targets.push({ target: oStart, guidePos: oStart, kind: "edge" });
        targets.push({ target: oEnd - size, guidePos: oEnd, kind: "edge" });
        targets.push({ target: oEnd, guidePos: oEnd, kind: "edge" });
        targets.push({ target: oStart - size, guidePos: oStart, kind: "edge" });
        targets.push({ target: oCenter - size / 2, guidePos: oCenter, kind: "center" });
        if (gap > 0) {
            targets.push({ target: oEnd + gap, guidePos: oEnd + gap / 2, kind: "gap" });
            targets.push({ target: oStart - gap - size, guidePos: oStart - gap / 2, kind: "gap" });
        }
    }
    return targets;
}

function _edgeTargets(others, areaSize, margin, gap, axis, movingSide) {
    // movingSide: "start" (left/top edge) or "end" (right/bottom edge)
    var targets = [
        { target: margin, guidePos: margin, kind: "margin" },
        { target: areaSize - margin, guidePos: areaSize - margin, kind: "margin" },
        { target: areaSize / 2, guidePos: areaSize / 2, kind: "center" }
    ];
    for (var i = 0; i < others.length; i++) {
        var o = others[i];
        var oStart = axis === "v" ? o.x : o.y;
        var oSize = axis === "v" ? o.width : o.height;
        var oEnd = oStart + oSize;
        var oCenter = oStart + oSize / 2;
        targets.push({ target: oStart, guidePos: oStart, kind: "edge" });
        targets.push({ target: oEnd, guidePos: oEnd, kind: "edge" });
        targets.push({ target: oCenter, guidePos: oCenter, kind: "center" });
        if (gap > 0) {
            if (movingSide === "start")
                targets.push({ target: oEnd + gap, guidePos: oEnd + gap / 2, kind: "gap" });
            else
                targets.push({ target: oStart - gap, guidePos: oStart - gap / 2, kind: "gap" });
        }
    }
    return targets;
}

// Compute snapped drag coordinates and active alignment guides.
function computeDragGuides(rect, others, area, options) {
    var o = _opts(options);
    var w = Math.max(0, _num(rect && rect.width, 0));
    var h = Math.max(0, _num(rect && rect.height, 0));
    var areaW = Math.max(w, _num(area && area.width, w));
    var areaH = Math.max(h, _num(area && area.height, h));
    var rawX = _num(rect && rect.x, 0);
    var rawY = _num(rect && rect.y, 0);
    var peers = _cleanRects(others);
    var guides = [];

    var maxX = Math.max(0, areaW - w);
    var maxY = Math.max(0, areaH - h);

    var bestX = o.guidesEnabled ? _pickClosest(rawX, _axisTargetsForRect(w, peers, areaW, o.margin, o.gap, "v"), o.threshold) : null;
    var bestY = o.guidesEnabled ? _pickClosest(rawY, _axisTargetsForRect(h, peers, areaH, o.margin, o.gap, "h"), o.threshold) : null;

    var x = bestX ? Math.round(bestX.target) : snapValue(rawX, o.gridEnabled, o.gridSize);
    var y = bestY ? Math.round(bestY.target) : snapValue(rawY, o.gridEnabled, o.gridSize);

    x = _clamp(x, 0, maxX);
    y = _clamp(y, 0, maxY);

    var snappedX = false;
    var snappedY = false;
    if (bestX && Math.abs(x - bestX.target) <= 1) {
        snappedX = true;
        _addGuideUnique(guides, { axis: "v", pos: Math.round(bestX.guidePos), kind: bestX.kind });
    }
    if (bestY && Math.abs(y - bestY.target) <= 1) {
        snappedY = true;
        _addGuideUnique(guides, { axis: "h", pos: Math.round(bestY.guidePos), kind: bestY.kind });
    }

    return {
        x: x,
        y: y,
        width: Math.round(w),
        height: Math.round(h),
        guides: guides,
        snappedX: snappedX,
        snappedY: snappedY
    };
}

// Compute snapped 8-way resize geometry and active alignment guides.
// edgeMask: { left: bool, right: bool, top: bool, bottom: bool }.
function computeResizeGuides(startRect, edgeMask, deltaX, deltaY, minW, minH, others, area, options) {
    var o = _opts(options);
    var mask = edgeMask && typeof edgeMask === "object" ? edgeMask : {};
    var sx = _num(startRect && startRect.x, 0);
    var sy = _num(startRect && startRect.y, 0);
    var sw = Math.max(1, _num(startRect && startRect.width, 1));
    var sh = Math.max(1, _num(startRect && startRect.height, 1));
    var areaW = Math.max(1, _num(area && area.width, sx + sw));
    var areaH = Math.max(1, _num(area && area.height, sy + sh));
    var effMinW = Math.min(areaW, Math.max(1, _num(minW, 1)));
    var effMinH = Math.min(areaH, Math.max(1, _num(minH, 1)));
    var dx = _num(deltaX, 0);
    var dy = _num(deltaY, 0);
    var peers = _cleanRects(others);
    var guides = [];

    var left = sx;
    var right = sx + sw;
    var top = sy;
    var bottom = sy + sh;

    if (mask.left) {
        var rawLeft = sx + dx;
        var hitL = o.guidesEnabled ? _pickClosest(rawLeft, _edgeTargets(peers, areaW, o.margin, o.gap, "v", "start"), o.threshold) : null;
        left = hitL ? Math.round(hitL.target) : snapValue(rawLeft, o.gridEnabled, o.gridSize);
        left = _clamp(left, 0, right - effMinW);
        if (hitL && Math.abs(left - hitL.target) <= 1)
            _addGuideUnique(guides, { axis: "v", pos: Math.round(hitL.guidePos), kind: hitL.kind });
    } else if (mask.right) {
        var rawRight = sx + sw + dx;
        var hitR = o.guidesEnabled ? _pickClosest(rawRight, _edgeTargets(peers, areaW, o.margin, o.gap, "v", "end"), o.threshold) : null;
        right = hitR ? Math.round(hitR.target) : snapValue(rawRight, o.gridEnabled, o.gridSize);
        right = _clamp(right, left + effMinW, areaW);
        if (hitR && Math.abs(right - hitR.target) <= 1)
            _addGuideUnique(guides, { axis: "v", pos: Math.round(hitR.guidePos), kind: hitR.kind });
    }

    if (mask.top) {
        var rawTop = sy + dy;
        var hitT = o.guidesEnabled ? _pickClosest(rawTop, _edgeTargets(peers, areaH, o.margin, o.gap, "h", "start"), o.threshold) : null;
        top = hitT ? Math.round(hitT.target) : snapValue(rawTop, o.gridEnabled, o.gridSize);
        top = _clamp(top, 0, bottom - effMinH);
        if (hitT && Math.abs(top - hitT.target) <= 1)
            _addGuideUnique(guides, { axis: "h", pos: Math.round(hitT.guidePos), kind: hitT.kind });
    } else if (mask.bottom) {
        var rawBottom = sy + sh + dy;
        var hitB = o.guidesEnabled ? _pickClosest(rawBottom, _edgeTargets(peers, areaH, o.margin, o.gap, "h", "end"), o.threshold) : null;
        bottom = hitB ? Math.round(hitB.target) : snapValue(rawBottom, o.gridEnabled, o.gridSize);
        bottom = _clamp(bottom, top + effMinH, areaH);
        if (hitB && Math.abs(bottom - hitB.target) <= 1)
            _addGuideUnique(guides, { axis: "h", pos: Math.round(hitB.guidePos), kind: hitB.kind });
    }

    return {
        x: Math.round(left),
        y: Math.round(top),
        width: Math.round(right - left),
        height: Math.round(bottom - top),
        guides: guides
    };
}

function rectsOverlap(a, b, pad) {
    var ra = _cleanRect(a);
    var rb = _cleanRect(b);
    if (!ra || !rb)
        return false;
    var p = _num(pad, 0);
    return ra.x < rb.x + rb.width + p && rb.x < ra.x + ra.width + p && ra.y < rb.y + rb.height + p && rb.y < ra.y + ra.height + p;
}

function findCollisions(rect, others, reserved, pad) {
    var widgets = [];
    var hitReserved = false;
    var peerList = _cleanRects(others);
    var resList = _cleanRects(reserved);
    for (var i = 0; i < peerList.length; i++) {
        if (rectsOverlap(rect, peerList[i], pad))
            widgets.push(peerList[i].id);
    }
    for (var j = 0; j < resList.length; j++) {
        if (rectsOverlap(rect, resList[j], pad)) {
            hitReserved = true;
            break;
        }
    }
    return {
        colliding: widgets.length > 0 || hitReserved,
        widgets: widgets,
        reserved: hitReserved
    };
}

// ---- WCAG 2.2 AA relative luminance & translucent surface floor ---------

function _parseHexRgb(value) {
    if (typeof value !== "string")
        return null;
    var m = /^#([0-9a-fA-F]{6})/.exec(value.trim());
    if (!m)
        return null;
    var hex = m[1];
    return [
        parseInt(hex.slice(0, 2), 16) / 255,
        parseInt(hex.slice(2, 4), 16) / 255,
        parseInt(hex.slice(4, 6), 16) / 255
    ];
}

function _linear(c) {
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function relativeLuminance(hexOrRgb) {
    var rgb = Array.isArray(hexOrRgb) ? hexOrRgb : _parseHexRgb(hexOrRgb);
    if (!rgb)
        return -1;
    return 0.2126 * _linear(rgb[0]) + 0.7152 * _linear(rgb[1]) + 0.0722 * _linear(rgb[2]);
}

function contrastRatio(lumA, lumB) {
    var hi = Math.max(lumA, lumB);
    var lo = Math.min(lumA, lumB);
    return (hi + 0.05) / (lo + 0.05);
}

// Returns the smallest alpha in [targetAlpha, 1] such that `inkHex` rendered
// over `panelHex` composited at `alpha` over `wallpaperLum` maintains at
// least `minRatio` (default 4.5:1, WCAG 2.2 AA normal text). When wallpaper
// luminance is unknown (< 0), checks against a moderate opposing mid-tone
// backdrop so translucent styles stay visually distinct without washing out.
function wcagFloorAlpha(panelHex, inkHex, targetAlpha, wallpaperLum, minRatio) {
    var alpha = _clamp(_num(targetAlpha, 1), 0, 1);
    var ratio = _num(minRatio, 4.5);
    var panelLum = relativeLuminance(panelHex);
    var inkLum = relativeLuminance(inkHex);
    if (panelLum < 0 || inkLum < 0)
        return alpha;

    var bgLum = typeof wallpaperLum === "number" && isFinite(wallpaperLum) && wallpaperLum >= 0 && wallpaperLum <= 1
        ? wallpaperLum
        : (inkLum > 0.5 ? 0.5 : 0.12);

    var panelRgb = _parseHexRgb(panelHex);
    var bgChan = bgLum <= 0.0031308 ? bgLum * 12.92 : 1.055 * Math.pow(bgLum, 1 / 2.4) - 0.055;
    bgChan = _clamp(bgChan, 0, 1);

    function blendedLum(a) {
        return relativeLuminance([
            panelRgb[0] * a + bgChan * (1 - a),
            panelRgb[1] * a + bgChan * (1 - a),
            panelRgb[2] * a + bgChan * (1 - a)
        ]);
    }

    if (contrastRatio(blendedLum(alpha), inkLum) >= ratio)
        return alpha;

    for (var step = Math.ceil(alpha * 50); step <= 50; step++) {
        var candidate = step / 50;
        if (contrastRatio(blendedLum(candidate), inkLum) >= ratio)
            return Math.round(candidate * 1000) / 1000;
    }
    return 1;
}

// ---- Multi-select alignment, distribution, match-size & smart auto-arrange -

// Align rectangles to the bounding-box edge or center of the selection.
// edge: "left" | "hcenter" | "right" | "top" | "vcenter" | "bottom"
function alignRects(rects, edge) {
    var list = _cleanRects(rects);
    if (list.length < 2)
        return list;
    var minX = list[0].x;
    var maxX = list[0].x + list[0].width;
    var minY = list[0].y;
    var maxY = list[0].y + list[0].height;
    for (var i = 1; i < list.length; i++) {
        if (list[i].x < minX)
            minX = list[i].x;
        if (list[i].x + list[i].width > maxX)
            maxX = list[i].x + list[i].width;
        if (list[i].y < minY)
            minY = list[i].y;
        if (list[i].y + list[i].height > maxY)
            maxY = list[i].y + list[i].height;
    }
    var cx = (minX + maxX) / 2;
    var cy = (minY + maxY) / 2;
    var out = [];
    for (var j = 0; j < list.length; j++) {
        var r = list[j];
        var nx = r.x;
        var ny = r.y;
        if (edge === "left")
            nx = Math.round(minX);
        else if (edge === "hcenter")
            nx = Math.round(cx - r.width / 2);
        else if (edge === "right")
            nx = Math.round(maxX - r.width);
        else if (edge === "top")
            ny = Math.round(minY);
        else if (edge === "vcenter")
            ny = Math.round(cy - r.height / 2);
        else if (edge === "bottom")
            ny = Math.round(maxY - r.height);
        out.push({ id: r.id, x: nx, y: ny, width: r.width, height: r.height });
    }
    return out;
}

// Distribute 3+ rectangles evenly along an axis between outermost bounds.
// axis: "horizontal" | "vertical"
function distributeRects(rects, axis) {
    var list = _cleanRects(rects);
    if (list.length < 3 || (axis !== "horizontal" && axis !== "vertical"))
        return list;
    var isH = axis === "horizontal";
    var indexed = list.map(function (r, idx) {
        return { idx: idx, r: r };
    });
    indexed.sort(function (a, b) {
        var pa = isH ? a.r.x : a.r.y;
        var pb = isH ? b.r.x : b.r.y;
        return pa !== pb ? pa - pb : a.idx - b.idx;
    });
    var first = indexed[0].r;
    var last = indexed[indexed.length - 1].r;
    var spanStart = isH ? first.x : first.y;
    var spanEnd = isH ? (last.x + last.width) : (last.y + last.height);
    var totalSize = 0;
    for (var i = 0; i < indexed.length; i++)
        totalSize += isH ? indexed[i].r.width : indexed[i].r.height;
    var gap = (spanEnd - spanStart - totalSize) / (indexed.length - 1);
    var out = new Array(list.length);
    var cursor = spanStart;
    for (var k = 0; k < indexed.length; k++) {
        var cur = indexed[k];
        var nx = cur.r.x;
        var ny = cur.r.y;
        if (k > 0 && k < indexed.length - 1) {
            if (isH)
                nx = Math.round(cursor);
            else
                ny = Math.round(cursor);
        }
        out[cur.idx] = { id: cur.r.id, x: nx, y: ny, width: cur.r.width, height: cur.r.height };
        cursor += (isH ? cur.r.width : cur.r.height) + gap;
    }
    return out;
}

// Match width or height of all selected rectangles to the largest along `dim`.
// dim: "width" | "height"
function matchSize(rects, dim) {
    var list = _cleanRects(rects);
    if (list.length < 2 || (dim !== "width" && dim !== "height"))
        return list;
    var target = 0;
    for (var i = 0; i < list.length; i++) {
        var s = dim === "width" ? list[i].width : list[i].height;
        if (s > target)
            target = s;
    }
    target = Math.round(target);
    return list.map(function (r) {
        return {
            id: r.id,
            x: r.x,
            y: r.y,
            width: dim === "width" ? target : r.width,
            height: dim === "height" ? target : r.height
        };
    });
}

// Reflow/pack rectangles into non-overlapping slots while preserving each
// widget's custom width & height and avoiding reserved zones.
function packRects(items, area, reserved, gap, safeMargin, gridSize) {
    var list = _cleanRects(items);
    var areaW = Math.max(1, Math.round(_num(area && area.width, 0)));
    var areaH = Math.max(1, Math.round(_num(area && area.height, 0)));
    var pad = Math.max(0, Math.round(_num(gap, STANDARD_GAP)));
    var margin = Math.max(0, Math.round(_num(safeMargin, SAFE_MARGIN)));
    var step = Math.max(1, Math.round(_num(gridSize, GRID)));
    var res = _cleanRects(reserved);
    var placed = [];
    var out = [];

    var minX = Math.min(margin, Math.max(0, Math.floor(areaW / 4)));
    var minY = Math.min(margin, Math.max(0, Math.floor(areaH / 4)));
    var maxRight = Math.max(minX + 1, areaW - minX);
    var maxBottom = Math.max(minY + 1, areaH - minY);

    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        var w = Math.min(Math.max(1, Math.round(item.width)), areaW);
        var h = Math.min(Math.max(1, Math.round(item.height)), areaH);
        var limX = Math.max(0, areaW - w);
        var limY = Math.max(0, areaH - h);
        var startX = Math.min(minX, limX);
        var startY = Math.min(minY, limY);
        var endX = Math.min(limX, Math.max(startX, maxRight - w));
        var endY = Math.min(limY, Math.max(startY, maxBottom - h));

        // Candidate Y coordinates: top margin plus bottom+pad of every placed/reserved rect.
        var ys = [startY];
        var blockers = res.concat(placed);
        for (var b = 0; b < blockers.length; b++) {
            var cy = Math.round(blockers[b].y + blockers[b].height + pad);
            if (cy >= startY && cy <= endY && ys.indexOf(cy) < 0)
                ys.push(cy);
        }
        ys.sort(function (a, b) { return a - b; });

        var chosen = null;
        for (var yi = 0; yi < ys.length && !chosen; yi++) {
            var y = ys[yi];
            var xs = [startX];
            for (var b2 = 0; b2 < blockers.length; b2++) {
                var cx = Math.round(blockers[b2].x + blockers[b2].width + pad);
                if (cx >= startX && cx <= endX && xs.indexOf(cx) < 0)
                    xs.push(cx);
            }
            xs.sort(function (a, b) { return a - b; });
            for (var xi = 0; xi < xs.length && !chosen; xi++) {
                var x = xs[xi];
                var cand = { id: item.id, x: x, y: y, width: w, height: h };
                var hit = false;
                for (var k = 0; k < blockers.length; k++) {
                    if (rectsOverlap(cand, blockers[k], pad - 1)) {
                        hit = true;
                        break;
                    }
                }
                if (!hit)
                    chosen = cand;
            }
        }

        // Fallback: scan on a coarse grid if tight packing around reserved zones failed.
        if (!chosen) {
            var scanStep = Math.max(step, 16);
            outer:
            for (var sy = startY; sy <= endY; sy += scanStep) {
                for (var sx = startX; sx <= endX; sx += scanStep) {
                    var c2 = { id: item.id, x: sx, y: sy, width: w, height: h };
                    var hit2 = false;
                    for (var k2 = 0; k2 < blockers.length; k2++) {
                        if (rectsOverlap(c2, blockers[k2], 0)) {
                            hit2 = true;
                            break;
                        }
                    }
                    if (!hit2) {
                        chosen = c2;
                        break outer;
                    }
                }
            }
        }

        // Final safety fallback: place cleanly inside bounds without losing the widget.
        if (!chosen)
            chosen = { id: item.id, x: startX, y: Math.min(endY, startY + i * step * 3), width: w, height: h };

        placed.push(chosen);
        out.push(chosen);
    }
    return out;
}
