// Generated from tianan-harmonyos by port.mjs
const Drawing=(()=>{
const SourceTool = {
    Pen: 'pen',
    Finger: 'touch'
}, TouchType = {
    Down: 'pointerdown',
    Move: 'pointermove',
    Up: 'pointerup',
    Cancel: 'pointercancel'
};
function accentColor(dark) {
    return dark ? '#82E3CB' : '#006F60';
}
function selectionColor(dark) {
    return dark ? '#183B35' : '#DCF4EC';
}
var Tool = /*#__PURE__*/ function(Tool) {
    Tool[Tool["Grip"] = 0] = "Grip";
    Tool[Tool["Undo"] = 1] = "Undo";
    Tool[Tool["Pen"] = 2] = "Pen";
    Tool[Tool["Pencil"] = 3] = "Pencil";
    Tool[Tool["Highlight"] = 4] = "Highlight";
    Tool[Tool["Eraser"] = 5] = "Eraser";
    Tool[Tool["Select"] = 6] = "Select";
    Tool[Tool["Text"] = 7] = "Text";
    Tool[Tool["Shape"] = 8] = "Shape";
    Tool[Tool["Photo"] = 9] = "Photo";
    Tool[Tool["Sticker"] = 10] = "Sticker";
    Tool[Tool["Laser"] = 12] = "Laser";
    Tool[Tool["Width"] = 13] = "Width";
    Tool[Tool["Color"] = 14] = "Color";
    Tool[Tool["Redo"] = 15] = "Redo";
    return Tool;
}(Tool || {});
const TOOL_NAMES = [
    '展开',
    '撤销',
    '圆珠笔',
    '铅笔',
    '荧光笔',
    '橡皮',
    '套索',
    '文字',
    '形状',
    '图片',
    '贴纸',
    '',
    '激光笔',
    '粗细',
    '颜色',
    '重做'
];
const SHAPES = [
    '智能',
    '直线',
    '折线',
    '箭头',
    '弧线',
    '正方形',
    '矩形',
    '直角三角形',
    '等腰三角形',
    '三角形',
    '五边形',
    '六边形',
    '圆',
    '椭圆',
    '扇形',
    '坐标轴'
];
const SNAP_NAMES = [
    '顶点吸附',
    '垂直吸附',
    '边界吸附',
    '平行等长吸附',
    '特殊角吸附'
];
class InkItem {
    tool;
    width;
    color;
    points = [];
    left = Infinity;
    top = Infinity;
    right = -Infinity;
    bottom = -Infinity;
    text = '';
    photo;
    photoWidth = 0;
    photoHeight = 0;
    rotation = 0;
    laserPoint = false;
    attachment = false;
    nib = 0;
    opacity = 1;
    figure = '';
    figureId = 0;
    linked = [];
    constructor(tool, width, color){
        this.tool = tool;
        this.width = width;
        this.color = color;
    }
    get boxed() {
        return this.tool === 7 || this.tool === 10 || this.tool === 9;
    }
    add(p) {
        this.points.push(p);
        const r = this.boxed ? 0 : this.width / 2;
        this.left = Math.min(this.left, p.x - r);
        this.top = Math.min(this.top, p.y - r);
        this.right = Math.max(this.right, p.x + r);
        this.bottom = Math.max(this.bottom, p.y + r);
    }
    get category() {
        if (this.attachment) return 3;
        if (this.tool === 9 || this.tool === 10) return 0;
        if (this.tool === 7) return 1;
        return 2;
    }
    copyStyle(scale = 1) {
        const item = new InkItem(this.tool, this.width * scale, this.color);
        item.text = this.text;
        item.photo = this.photo;
        item.photoWidth = this.photoWidth * scale;
        item.photoHeight = this.photoHeight * scale;
        item.rotation = this.rotation;
        item.attachment = this.attachment;
        item.nib = this.nib;
        item.opacity = this.opacity;
        item.figure = this.figure;
        item.figureId = this.figureId;
        item.linked = this.linked.slice();
        return item;
    }
    transform(dx = 0, dy = 0, scale = 1) {
        const item = this.copyStyle(scale);
        for (const p of this.points)item.add({
            x: p.x * scale + dx,
            y: p.y * scale + dy,
            force: p.force
        });
        return item;
    }
}
function bounds(items) {
    let x = Infinity, y = Infinity, right = 0, bottom = 0;
    for (const item of items){
        x = Math.min(x, item.left);
        y = Math.min(y, item.top);
        right = Math.max(right, item.right);
        bottom = Math.max(bottom, item.bottom);
    }
    return [
        x,
        y,
        right,
        bottom
    ];
}
function tipRadii(item, start) {
    const pts = item.points;
    const result = [];
    const soft = item.nib === 3;
    let distance = 0, previous = pts[start].force ?? 0.5;
    for(let i = start; i < pts.length; i++){
        const p = pts[i], a = pts[Math.max(start, i - 1)];
        const step = Math.sqrt((p.x - a.x) ** 2 + (p.y - a.y) ** 2);
        distance += step;
        const force = previous * 0.28 + (p.force ?? 0.5) * 0.72;
        previous = force;
        const spread = soft ? 0.045 + 0.455 * Math.pow(force, 0.78) : 0.10 + 0.4 * force;
        const lead = pts.length < 3 ? 1 : Math.min(1, 0.38 + distance / item.width);
        const drag = soft ? 1 - 0.22 * Math.min(1, step / item.width) : 1;
        result.push(item.width * (item.nib === 1 ? 0.17 : spread * lead * drag));
    }
    if (item.nib >= 2 && pts.length > 2) {
        let tail = 0;
        const fade = Math.max(0.01, Math.min(distance * 0.42, item.width * (soft ? 2.1 : 1.35)));
        for(let j = pts.length - 1; j > start && tail < fade; j--){
            result[j - start] *= Math.max(0.065, Math.pow(tail / fade, 0.78));
            tail += Math.sqrt((pts[j].x - pts[j - 1].x) ** 2 + (pts[j].y - pts[j - 1].y) ** 2);
        }
    }
    return result;
}
function penPath(ctx, item, start) {
    const pts = item.points;
    const radii = tipRadii(item, start);
    ctx.beginPath();
    for(let i = start; i < pts.length; i++){
        const p = pts[i], prev = pts[Math.max(0, i - 1)];
        const dx = p.x - prev.x, dy = p.y - prev.y;
        const distance = Math.sqrt(dx * dx + dy * dy);
        const force = p.force === undefined ? 0.55 : p.force;
        const width = item.width;
        if (item.nib === 1) {
            const rx = width * (0.21 + force * 0.23) * (dy + dx * 0.75 < 0 ? -1 : 1);
            const ry = rx * 0.75;
            ctx.moveTo(prev.x - rx, prev.y + ry);
            ctx.lineTo(prev.x + rx, prev.y - ry);
            ctx.lineTo(p.x + rx, p.y - ry);
            ctx.lineTo(p.x - rx, p.y + ry);
            ctx.closePath();
        }
        const r = radii[i - start];
        if (i > start && distance > 0) {
            const nx = -dy / distance, ny = dx / distance;
            const r0 = radii[i - start - 1];
            ctx.moveTo(prev.x + nx * r0, prev.y + ny * r0);
            ctx.lineTo(prev.x - nx * r0, prev.y - ny * r0);
            ctx.lineTo(p.x - nx * r, p.y - ny * r);
            ctx.lineTo(p.x + nx * r, p.y + ny * r);
            ctx.closePath();
        }
        ctx.moveTo(p.x + r, p.y);
        ctx.arc(p.x, p.y, r, 0, 2 * Math.PI);
    }
    ctx.fill();
    if (item.nib === 3 && pts.length > 3 && item.width >= 4) {
        ctx.beginPath();
        ctx.lineWidth = Math.min(0.8, item.width * 0.055);
        ctx.globalAlpha = item.opacity * 0.48;
        let travel = 0;
        for(let j = pts.length - 1; j > start && travel < item.width * 2.4; j--){
            const a = pts[j - 1], b = pts[j];
            const d = Math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2);
            if (d === 0) continue;
            const spread = Math.sin(Math.PI * travel / (item.width * 2.4));
            const r = Math.min(item.width * 0.48, radii[j - start] + item.width * 0.12 * spread);
            const x = b.x + (a.y - b.y) * r / d, y = b.y + (b.x - a.x) * r / d;
            if (!travel) ctx.moveTo(x, y);
            else ctx.lineTo(x, y);
            travel += d;
        }
        ctx.stroke();
    }
}
function paint(ctx, item, dark, start = 0) {
    ctx.save();
    const color = item.color || (dark ? '#F2F6F5' : '#142523');
    ctx.fillStyle = color;
    ctx.strokeStyle = color;
    const w = item.right - item.left, h = item.bottom - item.top;
    if (item.photo) {
        ctx.translate(item.left + w / 2, item.top + h / 2);
        ctx.rotate(item.rotation);
        ctx.drawImage(item.photo, -item.photoWidth / 2, -item.photoHeight / 2, item.photoWidth, item.photoHeight);
    } else if (item.boxed) {
        ctx.font = item.width + 'px sans-serif';
        ctx.textBaseline = 'middle';
        const rows = item.text.split('\n');
        for(let i = 0; i < rows.length; i++){
            ctx.fillText(rows[i], item.left, item.top + (i + 0.5) * h / rows.length, w);
        }
    } else {
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.lineWidth = item.width;
        ctx.globalAlpha = item.opacity;
        if (item.tool === 2 && item.nib !== 0) {
            penPath(ctx, item, start);
            ctx.restore();
            return;
        }
        if (item.tool === 12) {
            ctx.shadowBlur = 9;
            ctx.shadowColor = color;
            if (item.laserPoint) {
                const tip = item.points[item.points.length - 1];
                ctx.beginPath();
                ctx.arc(tip.x, tip.y, Math.max(4, item.width * 1.5), 0, Math.PI * 2);
                ctx.fill();
                ctx.restore();
                return;
            }
        }
        if (item.tool === 6) ctx.setLineDash([
            5,
            4
        ]);
        const line = item.points;
        ctx.beginPath();
        if (line.length === 1) {
            ctx.arc(line[0].x, line[0].y, item.width / 2, 0, 2 * Math.PI);
            ctx.fill();
        } else {
            ctx.moveTo(line[start].x, line[start].y);
            for(let i = start + 1; i < line.length; i++)ctx.lineTo(line[i].x, line[i].y);
            ctx.stroke();
        }
    }
    ctx.restore();
}
function layer(item) {
    if (item.tool === 9) return 0;
    if (item.tool === 4) return 1;
    return 2;
}
function replay(ctx, items, dark) {
    for (const item of items)paint(ctx, item, dark);
}
function isBrush(tool) {
    return tool === 2 || tool === 3 || tool === 4;
}
function maxInkWidth(tool) {
    if (tool === 7 || tool === 5) return 64;
    return tool === 4 ? 40 : 12;
}
function minInkWidth(tool) {
    return tool === 7 ? 12 : maxInkWidth(tool) > 12 ? 5 : 0.5;
}
const NIB_NAMES = [
    '圆珠笔',
    '钢笔',
    '秀丽笔',
    '毛笔'
];
const ERASERS = [
    '点擦除',
    '笔划擦除',
    '圈选擦除'
];
const TARGETS = [
    '图像',
    '文本框',
    '手写',
    '附件'
];
class InkCommands {
    choose = ()=>{};
    sample = ()=>{};
}
class FavoritePen {
    tool = 2;
    nib = 0;
    width = 2.2;
    color = '';
    opacity = 1;
}
function validColor(value) {
    return typeof value === 'string' && (value === '' || /^#[0-9a-fA-F]{6}$/.test(value));
}
class InkPreferences {
    brush = 2;
    widths = [
        0,
        0,
        2.2,
        1.4,
        16,
        20,
        1.5,
        22,
        2.2,
        0,
        42,
        0,
        3
    ];
    colors = [
        '',
        '',
        '',
        '',
        '#F4CC38',
        '',
        '#19AF99',
        '',
        '',
        '',
        '',
        '',
        '#FF252D'
    ];
    shape = '直线';
    manualShape = '直线';
    pauseShape = true;
    assist = true;
    anchorLock = true;
    snaps = [
        true,
        true,
        true,
        true,
        true
    ];
    guides = false;
    nib = 0;
    opacity = [
        1,
        1,
        1,
        0.68,
        0.43,
        1,
        1,
        1,
        1
    ];
    favorites = [];
    showFavorites = true;
    quickWidths = [
        1,
        2.2,
        5,
        0.7,
        1.4,
        3,
        9,
        16,
        28,
        1,
        2.2,
        5
    ];
    quickColors = [
        '#D77E7E',
        '#EF3929',
        '',
        '#D77E7E',
        '#EF3929',
        '',
        '#F4CC38',
        '#83DE82',
        '#F090AF',
        '#D77E7E',
        '#EF3929',
        ''
    ];
    recent;
    eraserMode = 1;
    highlightsOnly = false;
    laserPoint = false;
    pressureEraser = true;
    sensitivity = 75;
    wholeLoop = true;
    autoReturn = false;
    rectangle = false;
    targets = [
        true,
        true,
        true,
        true
    ];
    fingers = false;
    slot(tool, index) {
        return (tool === 3 ? 3 : tool === 4 ? 6 : tool === 8 ? 9 : 0) + index;
    }
    updatePreset(tool, index, value) {
        const slots = this.quickWidths.slice();
        slots[this.slot(tool, index)] = value;
        this.quickWidths = slots;
        this.setWidth(tool, value);
    }
    setWidth(tool, value) {
        const widths = this.widths.slice();
        widths[tool] = value;
        this.widths = widths;
    }
    setColor(tool, value, index = -1) {
        const colors = this.colors.slice();
        colors[tool] = value;
        this.colors = colors;
        if (isBrush(tool) || tool === 8) {
            const first = this.slot(tool, 0);
            if (index < 0 && this.quickColors.slice(first, first + 3).includes(value)) return;
            const slots = this.quickColors.slice();
            const destination = first + (index < 0 ? 0 : index);
            const duplicate = slots.slice(first, first + 3).indexOf(value);
            if (duplicate >= 0) slots[first + duplicate] = slots[destination];
            slots[destination] = value;
            this.quickColors = slots;
        }
    }
    setOpacity(tool, value) {
        const alpha = this.opacity.slice();
        alpha[tool] = value;
        this.opacity = alpha;
    }
    favoriteIndex(tool) {
        return this.favorites.findIndex((f)=>f.tool === tool && (tool !== 2 || f.nib === this.nib) && f.width === this.widths[tool] && f.color === this.colors[tool] && f.opacity === this.opacity[tool]);
    }
    toggleFavorite(tool) {
        const saved = this.favorites.slice();
        const i = this.favoriteIndex(tool);
        if (i >= 0) saved.splice(i, 1);
        else {
            const pen = new FavoritePen();
            pen.tool = tool;
            pen.nib = this.nib;
            pen.width = this.widths[tool];
            pen.color = this.colors[tool];
            pen.opacity = this.opacity[tool];
            saved.unshift(pen);
            this.showFavorites = true;
        }
        this.favorites = saved;
    }
    static restore(raw) {
        const prefs = new InkPreferences();
        if (!raw) return prefs;
        try {
            const saved = JSON.parse(raw);
            if (!saved) return prefs;
            prefs.guides = saved.guides === true;
            prefs.fingers = saved.fingers === true;
            prefs.showFavorites = saved.showFavorites !== false;
            prefs.rectangle = saved.rectangle === true;
            prefs.wholeLoop = saved.wholeLoop !== false;
            prefs.autoReturn = saved.autoReturn === true;
            prefs.highlightsOnly = saved.highlightsOnly === true;
            prefs.laserPoint = saved.laserPoint === true;
            prefs.pressureEraser = saved.pressureEraser !== false;
            if (NIB_NAMES[saved.nib]) prefs.nib = saved.nib;
            if (ERASERS[saved.eraserMode]) prefs.eraserMode = saved.eraserMode;
            if (Number.isFinite(saved.sensitivity)) prefs.sensitivity = Math.max(0, Math.min(100, saved.sensitivity));
            if (Array.isArray(saved.targets)) {
                prefs.targets = TARGETS.map((label, i)=>saved.targets[i === 3 && saved.targets.length === 5 ? 4 : i] !== false);
            }
            if (Array.isArray(saved.quickColors) && saved.quickColors.length === prefs.quickColors.length && saved.quickColors.every(validColor)) {
                prefs.quickColors = saved.quickColors;
            } else if (Array.isArray(saved.recent) && saved.recent.length === 2 && saved.recent.every(validColor)) {
                const currentPenColor = prefs.colors[2];
                let position = 0;
                for (const old of saved.recent){
                    if (old) {
                        prefs.setColor(2, old, position);
                        position++;
                    }
                }
                prefs.colors[2] = currentPenColor;
            }
            if (Array.isArray(saved.quickWidths)) {
                for (const t of [
                    2,
                    3,
                    4,
                    8
                ]){
                    for(let i = 0; i < 3; i++){
                        const j = prefs.slot(t, i), v = saved.quickWidths[j];
                        if (Number.isFinite(v) && v >= minInkWidth(t) && v <= maxInkWidth(t)) prefs.quickWidths[j] = v;
                    }
                }
            }
            if (Array.isArray(saved.favorites)) {
                prefs.favorites = saved.favorites.filter((f)=>!!f && isBrush(f.tool) && !!NIB_NAMES[f.nib] && validColor(f.color) && Number.isFinite(f.width) && f.width >= minInkWidth(f.tool) && f.width <= maxInkWidth(f.tool) && Number.isFinite(f.opacity) && f.opacity > 0 && f.opacity <= 1);
            }
            if (isBrush(saved.brush)) prefs.brush = saved.brush;
            if (SHAPES.includes(saved.shape)) prefs.shape = saved.shape;
            if (SHAPES.indexOf(saved.manualShape) > 0) prefs.manualShape = saved.manualShape;
            else if (prefs.shape !== '智能') prefs.manualShape = prefs.shape;
            prefs.pauseShape = saved.pauseShape !== false;
            prefs.assist = saved.assist !== false;
            prefs.anchorLock = saved.anchorLock !== false;
            if (Array.isArray(saved.snaps)) prefs.snaps = prefs.snaps.map((allowed, i)=>saved.snaps[i] !== false);
            const tools = [
                2,
                3,
                4,
                5,
                7,
                8,
                12
            ];
            for (const tool of tools){
                if ((isBrush(tool) || tool === 8) && Array.isArray(saved.opacity)) {
                    const alpha = saved.opacity[tool];
                    if (Number.isFinite(alpha) && alpha > 0 && alpha <= 1) prefs.opacity[tool] = alpha;
                }
                if (Array.isArray(saved.widths)) {
                    const width = saved.widths[tool];
                    if (Number.isFinite(width) && width >= minInkWidth(tool) && width <= maxInkWidth(tool)) {
                        prefs.widths[tool] = width;
                    }
                }
                if (Array.isArray(saved.colors)) {
                    const color = saved.colors[tool];
                    if (validColor(color)) {
                        prefs.setColor(tool, tool === 12 && color === '#ED394C' ? '#FF252D' : color);
                    }
                }
            }
        } catch (_) {}
        return prefs;
    }
}
function length(a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    return Math.sqrt(dx * dx + dy * dy);
}
function projected(p, a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const t = Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / Math.max(0.0001, dx * dx + dy * dy)));
    return {
        x: a.x + t * dx,
        y: a.y + t * dy
    };
}
function simplify(points, tolerance) {
    const result = [
        points[0]
    ];
    const pending = [
        points.length - 1
    ];
    let first = 0;
    while(pending.length > 0){
        const last = pending[pending.length - 1];
        let greatest = tolerance, at = -1;
        for(let i = first + 1; i < last; i++){
            const d = length(points[i], projected(points[i], points[first], points[last]));
            if (d > greatest) {
                greatest = d;
                at = i;
            }
        }
        if (at >= 0) pending.push(at);
        else {
            result.push(points[last]);
            first = last;
            pending.pop();
        }
    }
    return result;
}
function arrow(path, a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const k = Math.min(0.33, Math.max(10, path.width * 4) / Math.max(1, length(a, b)));
    path.add(b);
    path.add({
        x: b.x - k * (dx + dy / 2),
        y: b.y - k * (dy - dx / 2)
    });
    path.add(b);
    path.add({
        x: b.x - k * (dx - dy / 2),
        y: b.y - k * (dy + dx / 2)
    });
    path.add(b);
}
function recognize(raw) {
    const pts = raw.points;
    const a = pts[0], b = pts[pts.length - 1], r = raw.width / 2;
    const x = raw.left + r, y = raw.top + r;
    const w = raw.right - x - r, h = raw.bottom - y - r;
    const size = Math.max(w, h);
    if (size < 2 * r) return raw;
    const corners = simplify(pts, Math.max(r, size * 0.055));
    const box = new InkItem(8, raw.width, raw.color);
    box.opacity = raw.opacity;
    box.add({
        x: x,
        y: y
    });
    box.add({
        x: x + w,
        y: y + h
    });
    if (length(a, b) > size * 0.27 || Math.min(w, h) < size * 0.1) {
        let tip = a;
        for (const p of corners)if (length(a, p) > length(a, tip)) tip = p;
        if (length(a, tip) > length(a, b) * 1.09 && corners.length <= 6) {
            const result = new InkItem(8, raw.width, raw.color);
            result.opacity = raw.opacity;
            result.add(a);
            result.add(tip);
            return shapeOf(result, '箭头');
        }
        if (corners.length <= 2) return shapeOf(raw, '直线');
        if (corners.length >= 4 && corners.length <= 8 && length(a, b) >= size * 0.85) {
            let turn = 0, smooth = true;
            for(let i = 2; i < corners.length; i++){
                const u = corners[i - 2], v = corners[i - 1], z = corners[i];
                const cross = (v.x - u.x) * (z.y - v.y) - (v.y - u.y) * (z.x - v.x);
                const dot = (v.x - u.x) * (z.x - v.x) + (v.y - u.y) * (z.y - v.y);
                if (cross * turn < 0 || dot < 0.35 * length(u, v) * length(v, z)) smooth = false;
                turn = cross;
            }
            if (smooth) return shapeOf(raw, '弧线');
        }
        return corners.length <= 10 ? shapeOf(raw, '折线') : raw;
    }
    const vertices = corners.slice(0, corners.length - 1);
    if (vertices.length > 3 && length(a, projected(a, vertices[1], vertices[vertices.length - 1])) < size * 0.08) {
        vertices.shift();
    }
    if (vertices.length === 3) {
        const triangle = raw.copyStyle();
        triangle.figure = '三角形';
        for (const v of vertices)triangle.add(v);
        triangle.add(vertices[0]);
        return triangle;
    }
    if (vertices.length === 4) return shapeOf(box, '矩形');
    if (vertices.length === 5) return shapeOf(box, '五边形');
    if (vertices.length === 6) return shapeOf(box, '六边形');
    return shapeOf(box, Math.abs(w - h) < size * 0.12 ? '圆' : '椭圆');
}
function shapeOf(raw, kind) {
    if (raw.points.length < 2) return raw;
    if (kind === '智能') return recognize(raw);
    const path = raw.copyStyle();
    path.figure = kind;
    const a = raw.points[0], b = raw.points[raw.points.length - 1];
    const dx = b.x - a.x, dy = b.y - a.y, span = length(a, b);
    let w = Math.abs(dx), h = Math.abs(dy);
    if (kind === '正方形' || kind === '圆') {
        w = Math.min(w, h);
        h = w;
    }
    const x = dx < 0 ? a.x - w : a.x, y = dy < 0 ? a.y - h : a.y;
    const cx = x + w / 2, cy = y + h / 2;
    if (kind === '直线' || kind === '箭头') {
        path.add(a);
        if (kind === '箭头') arrow(path, a, b);
        else path.add(b);
    } else if (kind === '折线') {
        for (const vertex of simplify(raw.points, Math.max(raw.width, span * 0.035)))path.add(vertex);
    } else if (kind === '弧线') {
        let bend = 0;
        for (const p of raw.points){
            const d = ((p.y - a.y) * dx - (p.x - a.x) * dy) / Math.max(span, 0.01);
            if (Math.abs(d) > Math.abs(bend)) bend = d;
        }
        if (Math.abs(bend) < span * 0.08) bend = -span * 0.32;
        for(let i = 0; i <= 48; i++){
            const t = i / 48, k = 4 * t * (1 - t) * bend / Math.max(span, 0.01);
            path.add({
                x: a.x + t * dx - k * dy,
                y: a.y + t * dy + k * dx
            });
        }
    } else if (kind === '坐标轴') {
        const start = {
            x: x + w * 0.18,
            y: y + h * 0.82
        };
        path.add({
            x: x,
            y: start.y
        });
        path.add(start);
        arrow(path, start, {
            x: x + w,
            y: start.y
        });
        path.add(start);
        path.add({
            x: start.x,
            y: y + h
        });
        arrow(path, start, {
            x: start.x,
            y: y
        });
    } else if (kind === '五边形' || kind === '六边形') {
        const sides = kind === '五边形' ? 5 : 6;
        for(let i = 0; i < sides; i++){
            const angle = 2 * Math.PI * i / sides - (sides === 5 ? Math.PI / 2 : 0);
            path.add({
                x: cx + w / 2 * Math.cos(angle),
                y: cy + h / 2 * Math.sin(angle)
            });
        }
        path.add(path.points[0]);
    } else if (kind === '圆' || kind === '椭圆' || kind === '扇形') {
        const sector = kind === '扇形';
        if (sector) path.add({
            x: cx,
            y: cy
        });
        for(let i = 0; i <= (sector ? 56 : 80); i++){
            const t = Math.PI * i / 40;
            path.add({
                x: cx + w * Math.cos(t) / 2,
                y: cy - h * Math.sin(t) / 2
            });
        }
        if (sector) path.add({
            x: cx,
            y: cy
        });
    } else {
        if (kind === '三角形') {
            path.add({
                x: x + 0.35 * w,
                y: y
            });
            path.add({
                x: x + w,
                y: y + h * 0.68
            });
        } else {
            path.add({
                x: kind === '等腰三角形' ? cx : x,
                y: y
            });
            if (kind === '矩形' || kind === '正方形') path.add({
                x: x + w,
                y: y
            });
            path.add({
                x: x + w,
                y: y + h
            });
        }
        path.add({
            x: x,
            y: y + h
        });
        path.add(path.points[0]);
    }
    return path;
}
class Snap {
    point;
    relation;
    owner;
    edge;
    constructor(point, relation = -1, owner = 0, edge = []){
        this.point = point;
        this.relation = relation;
        this.owner = owner;
        this.edge = edge;
    }
}
function snapPoint(p, start, drawings, prefs, scale, directional) {
    let match = new Snap(p);
    if (!prefs.assist) return match;
    const tolerance = 10 / scale;
    const span = start ? length(start, p) : 0;
    let best = tolerance;
    const consider = (point, kind, item, edge)=>{
        const d = length(p, point);
        if (d > tolerance || start && length(start, point) < tolerance * 0.5) return;
        const score = d * (kind === 0 ? 0.45 : 1);
        if (kind === 2 && match.relation === 0) return;
        if (score < best || kind === 0 && match.relation === 2) {
            best = score;
            match = new Snap(point, kind, item.figureId, edge);
        }
    };
    for (const item of drawings){
        if (item.tool !== 8) continue;
        const curved = [
            '圆',
            '椭圆',
            '弧线',
            '扇形'
        ].includes(item.figure);
        for(let j = 0; j < item.points.length; j++){
            const b = item.points[j];
            if (prefs.snaps[0] && (!curved || j === 0 || j === item.points.length - 1 || j % 20 === 0)) {
                consider(b, 0, item, []);
            }
            if (!j) continue;
            const a = item.points[j - 1], dist = length(a, b);
            if (dist < 0.01) continue;
            if (prefs.snaps[2]) consider(projected(p, a, b), 2, item, [
                a,
                b
            ]);
            if (!start || !directional || curved || span < tolerance * 1.5) continue;
            const dx = b.x - a.x, dy = b.y - a.y;
            if (prefs.snaps[1]) {
                const amount = ((p.y - start.y) * dx - (p.x - start.x) * dy) / (dist * dist);
                if (Math.abs(amount) * dist > span * 0.98) {
                    consider({
                        x: start.x - dy * amount,
                        y: start.y + dx * amount
                    }, 1, item, [
                        a,
                        b
                    ]);
                }
            }
            if (prefs.snaps[3] && Math.abs(span - dist) <= tolerance) {
                consider({
                    x: start.x + dx,
                    y: start.y + dy
                }, 3, item, [
                    a,
                    b
                ]);
                consider({
                    x: start.x - dx,
                    y: start.y - dy
                }, 3, item, [
                    a,
                    b
                ]);
            }
        }
    }
    if (start && directional && prefs.snaps[4] && span > tolerance && match.relation < 0) {
        const theta = Math.atan2(p.y - start.y, p.x - start.x);
        const angle = Math.round(theta / (Math.PI / 12)) * Math.PI / 12;
        if (Math.abs(theta - angle) < 0.065) {
            match = new Snap({
                x: start.x + span * Math.cos(angle),
                y: start.y + span * Math.sin(angle)
            }, 4);
        }
    }
    return match;
}
function paintGuide(ctx, snap, start, scale, tint) {
    if (snap.relation < 0) return;
    const p = snap.point;
    ctx.save();
    ctx.lineWidth = 1.2 / scale;
    ctx.strokeStyle = tint;
    ctx.fillStyle = tint;
    ctx.setLineDash([
        4 / scale,
        3 / scale
    ]);
    ctx.beginPath();
    if (snap.edge.length === 2) {
        ctx.moveTo(snap.edge[0].x, snap.edge[0].y);
        ctx.lineTo(snap.edge[1].x, snap.edge[1].y);
    }
    ctx.moveTo(start.x, start.y);
    ctx.lineTo(p.x, p.y);
    ctx.stroke();
    ctx.setLineDash([]);
    ctx.beginPath();
    ctx.arc(p.x, p.y, 4 / scale, 0, Math.PI * 2);
    ctx.stroke();
    ctx.font = 12 / scale + 'px sans-serif';
    ctx.fillText(SNAP_NAMES[snap.relation], p.x + 9 / scale, p.y - 8 / scale);
    ctx.restore();
}
const DECAY_MS = 225;
const RETURN_MS = 380;
const EDGE_LIMIT = 44;
function resistEdge(current, proposed, minimum) {
    if (minimum >= 0) return 0;
    const edge = Math.max(minimum, Math.min(0, proposed));
    if (edge === proposed) return proposed;
    const side = proposed > 0 ? 1 : -1;
    const past = Math.max(0, (current - edge) * side);
    const delta = Math.abs(proposed - edge) - past;
    if (delta <= 0) return proposed;
    const remaining = Math.max(0, EDGE_LIMIT - past);
    return edge + side * (past + remaining * (1 - Math.exp(-0.38 * delta / EDGE_LIMIT)));
}
class PanVelocity {
    lastTime = 0;
    x = 0;
    y = 0;
    reset(time) {
        this.lastTime = time;
        this.x = 0;
        this.y = 0;
    }
    track(dx, dy, time) {
        const dt = time - this.lastTime;
        if (dt <= 0) return;
        if (dt > 100) {
            this.reset(time);
            return;
        }
        const weight = 1 - Math.exp(-dt / 32);
        this.x += (dx / dt - this.x) * weight;
        this.y += (dy / dt - this.y) * weight;
        this.lastTime = time;
    }
    release(horizontal, time) {
        const age = Math.max(0, time - this.lastTime);
        const speed = (horizontal ? this.x : this.y) * Math.max(0, Math.min(1, (95 - age) / 65));
        return Math.abs(speed) < 0.07 ? 0 : Math.max(-3.8, Math.min(3.8, speed));
    }
}
class ScrollAxis {
    duration = 0;
    start;
    travel;
    impact = Infinity;
    edge = 0;
    stretch = 0;
    springSpeed = 0;
    constructor(start, speed, minimum){
        this.start = start;
        this.travel = speed * DECAY_MS;
        if (minimum >= 0) {
            this.start = 0;
            this.travel = 0;
            return;
        }
        if (start > 0 || start < minimum) {
            this.impact = 0;
            this.edge = start > 0 ? 0 : minimum;
            this.stretch = start - this.edge;
            this.springSpeed = this.stretch * speed > 0 ? speed * 0.22 : 0;
            this.duration = RETURN_MS;
            return;
        }
        if (!speed) return;
        this.duration = DECAY_MS * Math.log(Math.abs(speed) / 0.008);
        this.edge = speed > 0 ? 0 : minimum;
        const fraction = (this.edge - start) / this.travel;
        if (fraction >= 1) return;
        const hit = -DECAY_MS * Math.log(1 - fraction);
        if (hit > this.duration) return;
        this.impact = hit;
        this.springSpeed = speed * (1 - fraction) * 0.55;
        this.duration = hit + RETURN_MS;
    }
    position(ms) {
        const elapsed = Math.min(ms, this.duration);
        if (elapsed < this.impact) return this.start + this.travel * (1 - Math.exp(-elapsed / DECAY_MS));
        if (elapsed >= this.duration) return this.edge;
        const t = elapsed - this.impact;
        const displacement = (this.stretch * (1 + 0.022 * t) + this.springSpeed * t) * Math.exp(-0.022 * t);
        return this.edge + Math.max(-EDGE_LIMIT, Math.min(EDGE_LIMIT, displacement));
    }
}
const LASSOS = [
    '自由套索',
    '矩形套索'
];
const LASER_COLORS = [
    '#FF252D',
    '#FFDC00',
    '#27CB08'
];
function hsvHex(h, s, v) {
    let result = '#';
    for (const shift of [
        5,
        3,
        1
    ]){
        const k = (h / 60 + shift) % 6;
        const c = v * (1 - s * Math.max(0, Math.min(k, 4 - k, 1)));
        result += Math.round(255 * c).toString(16).padStart(2, '0');
    }
    return result.toUpperCase();
}
class InkColor {
    hue = 360;
    saturation = 0;
    inkValue = 0;
    hexText = "";
    readHex(hex) {
        const r = parseInt(hex.slice(1, 3), 16) / 255;
        const g = parseInt(hex.slice(3, 5), 16) / 255;
        const b = parseInt(hex.slice(5, 7), 16) / 255;
        const peak = Math.max(r, g, b), d = peak - Math.min(r, g, b);
        if (d > 0) {
            const t = peak === r ? (g - b) / d : peak === g ? 2 + (b - r) / d : 4 + (r - g) / d;
            this.hue = (t + 6) % 6 * 60;
        }
        this.inkValue = peak;
        this.saturation = peak > 0 ? d / peak : 0;
        this.hexText = hex.toUpperCase();
    }
}
function distanceSquared(p, a, b) {
    const dx = b.x - a.x, dy = b.y - a.y;
    const length = dx * dx + dy * dy;
    const t = length ? Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0;
    const x = p.x - a.x - t * dx, y = p.y - a.y - t * dy;
    return x * x + y * y;
}
function side(p, a, b) {
    return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);
}
function touches(line, a, b, radius) {
    const r = radius + line.width / 2;
    if (line.left > Math.max(a.x, b.x) + r || line.right < Math.min(a.x, b.x) - r || line.top > Math.max(a.y, b.y) + r || line.bottom < Math.min(a.y, b.y) - r) return false;
    let prev = line.points[0];
    for (const p of line.points){
        if (distanceSquared(p, a, b) <= r * r || distanceSquared(a, prev, p) <= r * r || distanceSquared(b, prev, p) <= r * r || side(p, a, b) * side(prev, a, b) < 0 && side(a, prev, p) * side(b, prev, p) < 0) return true;
        prev = p;
    }
    return false;
}
function inside(p, polygon) {
    let found = false;
    let a = polygon[polygon.length - 1];
    for (const b of polygon){
        if (b.y > p.y !== a.y > p.y && p.x < (a.x - b.x) * (p.y - b.y) / (a.y - b.y) + b.x) {
            found = !found;
        }
        a = b;
    }
    return found;
}
function contains(box, p, margin) {
    return p.x >= box[0] - margin && p.x <= box[2] + margin && p.y >= box[1] - margin && p.y <= box[3] + margin;
}
function rectangle(a, b) {
    return [
        a,
        {
            x: b.x,
            y: a.y
        },
        b,
        {
            x: a.x,
            y: b.y
        },
        a
    ];
}
function cutStroke(item, removed, step) {
    const parts = [];
    let fragment = null;
    let changed = false;
    let a = item.points[0];
    for (const b of item.points){
        const dx = b.x - a.x, dy = b.y - a.y;
        const n = Math.max(1, Math.ceil(Math.sqrt(dx * dx + dy * dy) / step));
        let previous = a;
        for(let j = 1; j <= n; j++){
            const p = j === n ? b : {
                x: a.x + dx * j / n,
                y: a.y + dy * j / n,
                force: b.force
            };
            if (removed(p)) {
                changed = true;
                if (fragment && j > 1) fragment.add(previous);
                fragment = null;
            } else if (!fragment) {
                fragment = item.copyStyle();
                fragment.add(p);
                parts.push(fragment);
            } else if (j === n) fragment.add(p);
            previous = p;
        }
        a = b;
    }
    return changed ? parts : [
        item
    ];
}
function erasable(item, prefs) {
    if (item.boxed) return false;
    return !prefs.highlightsOnly || item.tool === 4;
}
class Sheet {
    items = [];
    history = [];
    future = [];
}
class InkPad {
    sheets = [
        new Sheet()
    ];
    sheet = 0;
    get items() {
        return this.sheets[this.sheet].items;
    }
    set items(value) {
        this.sheets[this.sheet].items = value;
    }
    get history() {
        return this.sheets[this.sheet].history;
    }
    get future() {
        return this.sheets[this.sheet].future;
    }
    get sheetNumber() {
        return this.sheet + 1;
    }
    get sheetCount() {
        return this.sheets.length;
    }
    selected = [];
    clipboard = [];
    lasers = [];
    timers = [];
    active = -1;
    drawing = null;
    previous = {
        x: 0,
        y: 0
    };
    origin = {
        x: 0,
        y: 0
    };
    moving = [];
    movingIndices = [];
    resizing = false;
    recorded = false;
    fromPen = false;
    pendingTip = false;
    get waitingForPressure() {
        return this.pendingTip;
    }
    pinching = null;
    pinchAngle = 0;
    pinchSpan = 0;
    width = 0;
    height = 0;
    scale = 1;
    zoom = 1;
    viewX = 0;
    viewY = 0;
    zoomSpan = 0;
    zoomStart = 1;
    zoomAnchor = {
        x: 0,
        y: 0
    };
    panId = -1;
    panX = 0;
    panY = 0;
    panVelocity = new PanVelocity();
    viewMotion = null;
    onViewMotion = ()=>{};
    get slidingView() {
        return this.viewMotion !== null;
    }
    get draggingView() {
        return this.panId >= 0;
    }
    get paperHeight() {
        return Math.max(this.height, Math.min(2400, 3 * this.height));
    }
    get zoomPercent() {
        return Math.round(this.zoom * 100);
    }
    get pinchingView() {
        return this.zoomSpan > 0;
    }
    get scrollX() {
        return 0 - this.viewX;
    }
    get scrollWidth() {
        return this.width * this.zoom;
    }
    get scrollY() {
        return 0 - this.viewY;
    }
    get scrollHeight() {
        return this.paperHeight * this.zoom;
    }
    get displayScale() {
        return this.scale * this.zoom;
    }
    pageX(x) {
        return (x - this.viewX) / this.zoom;
    }
    pageY(y) {
        return (y - this.viewY) / this.zoom;
    }
    dark = false;
    guides = false;
    ctx = null;
    shape = '直线';
    nextFigure = 1;
    startSnap = null;
    endSnap = null;
    recognitionTimer = -1;
    pausedFigure = null;
    pausedAt = null;
    onSelection = ()=>{};
    onTextTap = ()=>{};
    get count() {
        return this.sheets.reduce((total, page)=>total + page.items.length, 0);
    }
    get hasSelection() {
        return this.selected.length > 0;
    }
    switchSheet(number) {
        if (number < 1 || number > this.sheets.length + 1) return;
        this.deselect();
        this.lasers = [];
        if (number > this.sheets.length) this.sheets.push(new Sheet());
        this.sheet = number - 1;
        this.resetView();
        this.layout(this.width, this.height);
    }
    arrange(front) {
        if (!this.selected.length) return;
        this.record();
        const rest = this.items.filter((item)=>!this.selected.includes(item));
        const ordered = front ? rest.concat(this.selected) : this.selected.concat(rest);
        this.items = [];
        for (const item of ordered)this.insert(item);
        this.redraw();
    }
    sample(x, y) {
        if (!this.ctx) return '';
        const rgba = this.ctx.getImageData(x * this.ctx.density, y * this.ctx.density, 1, 1).data;
        if (rgba.length < 4 || rgba[3] === 0) return this.dark ? '#252B2C' : '#EFF3F2';
        return '#' + [
            rgba[0],
            rgba[1],
            rgba[2]
        ].map((c)=>c.toString(16).padStart(2, '0')).join('');
    }
    clearStrokes() {
        this.deselect();
        const kept = this.items.filter((item)=>item.boxed);
        if (kept.length === this.items.length) return false;
        this.record();
        this.items = kept;
        this.redraw();
        return true;
    }
    get canUndo() {
        return this.history.length > 0;
    }
    get canRedo() {
        return this.future.length > 0;
    }
    get canPaste() {
        return this.clipboard.length > 0;
    }
    selectionFrame() {
        if (!this.selected.length) return [];
        const box = bounds(this.selected);
        return [
            box[0] * this.displayScale + this.viewX,
            box[1] * this.displayScale + this.viewY,
            box[2] * this.displayScale + this.viewX,
            box[3] * this.displayScale + this.viewY
        ];
    }
    selectionColor() {
        const item = this.selected.find((entry)=>!entry.photo);
        return item ? item.color : '';
    }
    attach(ctx, dark, guides = false) {
        this.guides = guides;
        this.ctx = ctx;
        this.dark = dark;
        this.redraw();
    }
    endStroke() {
        this.stopViewMotion();
        if (this.recognitionTimer !== -1) clearTimeout(this.recognitionTimer);
        this.recognitionTimer = -1;
        this.pausedFigure = null;
        this.pausedAt = null;
        this.startSnap = null;
        this.endSnap = null;
        const line = this.drawing;
        const pending = this.pendingTip;
        this.pendingTip = false;
        this.active = -1;
        this.drawing = null;
        this.moving = [];
        this.movingIndices = [];
        this.pinching = null;
        this.recorded = false;
        if (line && line.tool === 12 && line.laserPoint) this.redraw();
        if (line && line.tool === 12 && !line.laserPoint) {
            this.lasers.push(line);
            const timer = setTimeout(()=>{
                this.lasers = this.lasers.filter((item)=>item !== line);
                this.timers = this.timers.filter((id)=>id !== timer);
                this.redraw();
            }, 2000);
            this.timers.push(timer);
        }
        if (pending || line && (line.tool === 6 || line.tool === 8)) this.redraw();
    }
    detach() {
        this.onViewMotion = ()=>{};
        this.endStroke();
        this.ctx = null;
        this.width = 0;
        this.height = 0;
        this.onSelection = ()=>{};
        this.onTextTap = ()=>{};
        this.selected = [];
        for (const timer of this.timers)clearTimeout(timer);
        this.timers = [];
        this.lasers = [];
    }
    resetView() {
        this.stopViewMotion();
        this.zoom = 1;
        this.viewX = 0;
        this.viewY = 0;
    }
    placeView(zoom, x, y) {
        if (zoom === this.zoom && x === this.viewX && y === this.viewY) return;
        this.zoom = zoom;
        this.viewX = x;
        this.viewY = y;
        this.redraw();
    }
    updateView(zoom, x, y, elastic) {
        const minX = this.width - this.width * zoom;
        const minY = this.height - this.paperHeight * zoom;
        const left = elastic ? resistEdge(this.viewX, x, minX) : Math.max(minX, Math.min(0, x));
        const top = elastic ? resistEdge(this.viewY, y, minY) : Math.max(minY, Math.min(0, y));
        this.placeView(zoom, left, zoom === 1 && this.zoom > 1 ? 0 : top);
    }
    stopViewMotion() {
        const motion = this.viewMotion;
        const navigating = this.pinchingView || this.draggingView || this.slidingView;
        this.viewMotion = null;
        this.zoomSpan = 0;
        this.panId = -1;
        motion?.cancel();
        if (!navigating) return;
        this.updateView(this.zoom, this.viewX, this.viewY, false);
        this.onViewMotion(false);
    }
    glide(ui, time) {
        const x = new ScrollAxis(this.viewX, this.panVelocity.release(true, time), this.width - this.scrollWidth);
        const y = new ScrollAxis(this.viewY, this.panVelocity.release(false, time), this.height - this.scrollHeight);
        const duration = Math.ceil(Math.max(x.duration, y.duration));
        if (!duration) return;
        const motion = ui.createAnimator({
            duration: duration,
            easing: 'linear',
            delay: 0,
            fill: 'forwards',
            direction: 'normal',
            iterations: 1,
            begin: 0,
            end: 1
        });
        this.viewMotion = motion;
        motion.onFrame = (progress)=>{
            if (this.viewMotion !== motion) return;
            const elapsed = progress * duration;
            this.placeView(this.zoom, x.position(elapsed), y.position(elapsed));
            this.onViewMotion(true);
        };
        motion.onFinish = ()=>{
            if (this.viewMotion !== motion) return;
            this.viewMotion = null;
            this.updateView(this.zoom, x.position(duration), y.position(duration), false);
            this.onViewMotion(false);
        };
        motion.play();
    }
    navigateView(event, ui, reducedMotion) {
        if (this.active !== -1 || event.type === TouchType.Cancel || !this.width || !this.height) {
            this.stopViewMotion();
            return;
        }
        const time = event.timestamp / 1000000;
        const contacts = event.type === TouchType.Up ? event.touches.filter((t)=>!event.changedTouches.some((up)=>up.id === t.id)) : event.touches;
        if (!contacts.length && event.type === TouchType.Up) {
            const release = this.pinchingView || this.draggingView;
            this.zoomSpan = 0;
            this.panId = -1;
            if (release && !reducedMotion) this.glide(ui, time);
            else this.updateView(this.zoom, this.viewX, this.viewY, false);
            return;
        }
        if (contacts.length === 1) {
            const wasPinching = this.pinchingView;
            this.zoomSpan = 0;
            const finger = contacts[0];
            if (event.type === TouchType.Down || wasPinching) {
                this.panId = finger.id;
                if (!wasPinching) this.panVelocity.reset(time);
            } else if (event.type === TouchType.Move && finger.id === this.panId) {
                const dx = finger.x - this.panX, dy = finger.y - this.panY;
                this.panVelocity.track(dx, dy, time);
                this.updateView(this.zoom, this.viewX + dx, this.viewY + dy, !reducedMotion);
            } else {
                this.stopViewMotion();
                return;
            }
            this.panX = finger.x;
            this.panY = finger.y;
            return;
        }
        if (contacts.length !== 2) {
            this.stopViewMotion();
            return;
        }
        this.panId = -1;
        const a = contacts[0], b = contacts[1];
        const centerX = (a.x + b.x) / 2, centerY = (a.y + b.y) / 2;
        const span = Math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2);
        if (event.type === TouchType.Down || event.type === TouchType.Up) {
            this.panVelocity.reset(time);
            this.panX = centerX;
            this.panY = centerY;
            this.zoomSpan = Math.max(8, span);
            this.zoomStart = this.zoom;
            this.zoomAnchor = {
                x: this.pageX(centerX),
                y: this.pageY(centerY)
            };
            return;
        }
        if (event.type !== TouchType.Move || !this.zoomSpan) return;
        const requested = Math.max(1, Math.min(4, this.zoomStart * span / this.zoomSpan));
        const next = requested > 1 && requested < 4 && Math.abs(requested - this.zoom) < 0.002 ? this.zoom : requested;
        if (next === 1 && this.zoom > 1) this.panVelocity.reset(time);
        else this.panVelocity.track(centerX - this.panX, centerY - this.panY, time);
        this.panX = centerX;
        this.panY = centerY;
        this.updateView(next, centerX - this.zoomAnchor.x * next, centerY - this.zoomAnchor.y * next, !reducedMotion && next === this.zoom);
        this.zoomAnchor.x = this.pageX(centerX);
        this.zoomAnchor.y = this.pageY(centerY);
    }
    layout(width, height) {
        if (this.width !== width || this.height !== height) this.resetView();
        this.width = width;
        this.height = height;
        if (width <= 0 || height <= 0) return;
        const box = bounds(this.items);
        this.scale = Math.min(1, width / (box[2] + 3), this.paperHeight / (box[3] + 3));
        this.redraw();
    }
    redraw() {
        const ctx = this.ctx;
        if (!ctx || !this.width || !this.height) return;
        ctx.setTransform(ctx.density, 0, 0, ctx.density, 0, 0);
        ctx.clearRect(0, 0, this.width, this.height);
        ctx.translate(this.viewX, this.viewY);
        ctx.scale(this.zoom, this.zoom);
        if (this.guides) {
            ctx.save();
            ctx.strokeStyle = this.dark ? '#414A4B' : '#D4E0DD';
            ctx.lineWidth = 0.65;
            ctx.beginPath();
            for(let y = 36; y < this.paperHeight; y += 36){
                ctx.moveTo(0, y);
                ctx.lineTo(this.width, y);
            }
            ctx.stroke();
            ctx.restore();
        }
        ctx.scale(this.scale, this.scale);
        const top = this.pageY(0) / this.scale;
        const bottom = this.pageY(this.height) / this.scale;
        const left = this.pageX(0) / this.scale;
        const right = this.pageX(this.width) / this.scale;
        for (const item of this.items){
            if (item.bottom < top || item.top > bottom || item.right < left || item.left > right) continue;
            paint(ctx, item, this.dark);
        }
        replay(ctx, this.lasers, this.dark);
        if (this.pendingTip && this.drawing) paint(ctx, this.drawing, this.dark);
        const line = this.drawing;
        if (line && (line.tool === 6 || line.tool === 12 || line.tool === 8)) {
            if (line.tool === 8) {
                const preview = this.shape === '智能' ? this.pausedFigure || line : shapeOf(line, this.shape);
                paint(ctx, preview, this.dark);
                if (this.startSnap) paintGuide(ctx, this.startSnap, this.origin, this.displayScale, accentColor(this.dark));
                if (this.endSnap) paintGuide(ctx, this.endSnap, this.origin, this.displayScale, accentColor(this.dark));
            } else paint(ctx, line, this.dark);
        }
        if (this.selected.length > 0) {
            const box = bounds(this.selected);
            const u = 1 / this.displayScale;
            ctx.save();
            ctx.lineWidth = 1.5 * u;
            ctx.strokeStyle = accentColor(this.dark);
            ctx.setLineDash([
                5 * u,
                3 * u
            ]);
            ctx.strokeRect(box[0] - 3 * u, box[1] - 3 * u, box[2] - box[0] + 6 * u, box[3] - box[1] + 6 * u);
            ctx.fillStyle = '#078C7B';
            ctx.beginPath();
            ctx.arc(box[2] + 3 * u, box[3] + 3 * u, 6 * u, 0, 2 * Math.PI);
            ctx.fill();
            ctx.restore();
        }
    }
    record() {
        this.sheets[this.sheet].future = [];
        this.history.push(this.items.slice());
        if (this.history.length > 80) this.history.shift();
    }
    insert(item) {
        let i = this.items.length;
        while(i && layer(this.items[i - 1]) > layer(item))i--;
        this.items.splice(i, 0, item);
    }
    select(items) {
        this.selected = items;
        this.onSelection(items.length, items.some((item)=>!item.photo));
        this.redraw();
    }
    deselect() {
        this.endStroke();
        if (this.selected.length) this.select([]);
    }
    undo(redo = false) {
        this.endStroke();
        const snapshot = (redo ? this.future : this.history).pop();
        if (!snapshot) return;
        (redo ? this.history : this.future).push(this.items);
        this.items = snapshot;
        this.select([]);
        this.layout(this.width, this.height);
    }
    clear() {
        this.endStroke();
        if (!this.items.length) return;
        this.record();
        this.items = [];
        this.scale = 1;
        this.resetView();
        this.select([]);
    }
    copy() {
        this.clipboard = this.selected.slice();
    }
    pasteOffset(first, last, viewport, extent, page) {
        const size = last - first;
        const visible = extent / this.displayScale;
        const origin = viewport / this.scale;
        const desired = first + 18 / this.displayScale;
        const placed = size > visible ? origin + (visible - size) / 2 : Math.max(origin, Math.min(desired, origin + visible - size));
        return Math.max(0, Math.min(placed, page / this.scale - size)) - first;
    }
    paste() {
        if (!this.canPaste) return;
        this.endStroke();
        this.record();
        const box = bounds(this.clipboard);
        const dx = this.pasteOffset(box[0], box[2], this.pageX(0), this.width, this.width);
        const dy = this.pasteOffset(box[1], box[3], this.pageY(0), this.height, this.paperHeight);
        const added = this.clipboard.map((item)=>item.transform(dx, dy));
        const ids = new Map();
        for (const item of added){
            if (item.figureId) {
                ids.set(item.figureId, this.nextFigure);
                item.figureId = this.nextFigure++;
            }
        }
        for (const item of added){
            item.linked = item.linked.map((id)=>ids.get(id) || 0).filter((id)=>id > 0);
            this.insert(item);
        }
        this.select(added);
        this.layout(this.width, this.height);
    }
    removeSelected() {
        this.endStroke();
        this.record();
        this.items = this.items.filter((item)=>!this.selected.includes(item));
        this.select([]);
    }
    recolor(color) {
        this.endStroke();
        this.record();
        const next = [];
        for (const item of this.selected){
            const changed = item.transform();
            if (!changed.photo) changed.color = color;
            this.items[this.items.indexOf(item)] = changed;
            next.push(changed);
        }
        this.select(next);
    }
    place(item, x, y, w, h) {
        const left = Math.max(0, Math.min(x, this.width - w));
        const top = Math.max(0, Math.min(y, this.paperHeight - h));
        item.add({
            x: left / this.scale,
            y: top / this.scale
        });
        item.add({
            x: (left + w) / this.scale,
            y: (top + h) / this.scale
        });
        this.record();
        this.insert(item);
        this.select([
            item
        ]);
    }
    insertPhoto(photo, w, h, attachment = false) {
        const item = new InkItem(9, 0, '');
        item.photo = photo;
        item.attachment = attachment;
        const factor = 0.64 * Math.min(this.width / w, this.height / h) / this.zoom;
        item.photoWidth = factor * w / this.scale;
        item.photoHeight = factor * h / this.scale;
        this.place(item, this.pageX(this.width / 2) - factor * w / 2, this.pageY(this.height / 2) - factor * h / 2, factor * w, factor * h);
    }
    insertText(text, x, y, size, color, sticker, edit) {
        const ctx = this.ctx;
        if (!ctx || !text.trim()) return;
        x = this.pageX(x);
        y = this.pageY(y);
        const old = edit ? this.selected[0] : undefined;
        if (old) {
            x = old.left * this.scale;
            y = old.top * this.scale;
            size = old.width * this.scale;
            color = old.color;
        }
        const item = new InkItem(sticker ? 10 : 7, size / this.scale, color);
        item.text = text;
        ctx.save();
        ctx.font = size + 'px sans-serif';
        let w = size;
        const rows = text.split('\n');
        for (const row of rows)w = Math.max(w, ctx.measureText(row).width + 2);
        ctx.restore();
        const h = size * 1.35 * rows.length;
        const fit = Math.min(1, this.width / w, this.height / h);
        item.width *= fit;
        if (sticker) {
            x -= w * fit / 2;
            y -= h * fit / 2;
        }
        this.place(item, x, y, w * fit, h * fit);
        if (old) {
            this.items.splice(this.items.indexOf(old), 1);
            this.redraw();
        }
    }
    pinchPhoto(event) {
        if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
            if (this.pinching) this.endStroke();
            return false;
        }
        if (this.active !== -1 || this.selected.length !== 1 || !this.selected[0].photo || event.touches.length !== 2) return false;
        const a = event.touches[0], b = event.touches[1];
        const x = this.pageX((a.x + b.x) / 2) / this.scale;
        const y = this.pageY((a.y + b.y) / 2) / this.scale;
        const dx = a.x - b.x, dy = a.y - b.y;
        const span = Math.sqrt(dx * dx + dy * dy);
        if (span < 8) return false;
        const angle = Math.atan2(dy, dx);
        if (event.type === TouchType.Down) {
            if (!contains(bounds(this.selected), {
                x: x,
                y: y
            }, 8 / this.displayScale)) return false;
            this.pinching = this.selected[0];
            this.pinchAngle = angle;
            this.pinchSpan = span;
            this.origin = {
                x: x,
                y: y
            };
            this.recorded = false;
            return false;
        }
        const old = this.pinching;
        if (!old) return false;
        const item = new InkItem(9, 0, '');
        item.photo = old.photo;
        item.attachment = old.attachment;
        item.rotation = old.rotation + angle - this.pinchAngle;
        const cos = Math.abs(Math.cos(item.rotation)), sin = Math.abs(Math.sin(item.rotation));
        const w = old.photoWidth * cos + old.photoHeight * sin;
        const h = old.photoWidth * sin + old.photoHeight * cos;
        const maxX = this.width / this.scale, maxY = this.paperHeight / this.scale;
        const factor = Math.min(maxX / w, maxY / h, Math.max(24 / (this.scale * Math.max(w, h)), span / this.pinchSpan));
        item.photoWidth = old.photoWidth * factor;
        item.photoHeight = old.photoHeight * factor;
        const left = Math.max(0, Math.min(maxX - w * factor, (old.left + old.right - w * factor) / 2 + x - this.origin.x));
        const top = Math.max(0, Math.min(maxY - h * factor, (old.top + old.bottom - h * factor) / 2 + y - this.origin.y));
        item.add({
            x: left,
            y: top
        });
        item.add({
            x: left + w * factor,
            y: top + h * factor
        });
        if (!this.recorded) this.record();
        this.recorded = true;
        this.items[this.items.indexOf(this.selected[0])] = item;
        this.selected[0] = item;
        this.redraw();
        return true;
    }
    erase(from, to, radius, prefs, loop = []) {
        const circling = loop.length > 2;
        let changed = false;
        const result = [];
        for (const item of this.items){
            if (!erasable(item, prefs) || !circling && !touches(item, from, to, radius)) {
                result.push(item);
                continue;
            }
            if (circling || prefs.eraserMode === 0) {
                const r = radius + item.width / 2;
                const parts = cutStroke(item, (p)=>circling ? inside(p, loop) : distanceSquared(p, from, to) <= r * r, Math.max(0.5, Math.min(2 / this.scale, radius / 2)));
                if (parts[0] === item) {
                    result.push(item);
                    continue;
                }
                if (!circling || !prefs.wholeLoop) {
                    for (const part of parts)result.push(part);
                }
            }
            changed = true;
        }
        if (changed) {
            if (!this.recorded) this.record();
            this.recorded = true;
            this.items = result;
            this.redraw();
        }
        return changed;
    }
    includeLocked() {
        const ids = new Set();
        for (const item of this.moving)if (item.figureId) ids.add(item.figureId);
        const present = new Set();
        for (const item of this.items)if (item.figureId) present.add(item.figureId);
        if (!ids.size) return;
        let previous = 0;
        while(previous !== ids.size){
            previous = ids.size;
            for (const item of this.items){
                if (!item.figureId) continue;
                if (ids.has(item.figureId) || item.linked.some((id)=>ids.has(id))) {
                    ids.add(item.figureId);
                    for (const id of item.linked)if (present.has(id)) ids.add(id);
                }
            }
        }
        for (const item of this.items){
            if (ids.has(item.figureId) && !this.selected.includes(item)) this.moving.push(item);
        }
    }
    beginSelection(p, lock) {
        if (this.selected.length) {
            const box = bounds(this.selected);
            this.resizing = Math.abs(box[2] + 3 / this.displayScale - p.x) < 10 / this.displayScale && Math.abs(box[3] + 3 / this.displayScale - p.y) < 10 / this.displayScale;
            if (this.resizing || contains(box, p, 4 / this.displayScale)) {
                this.moving = this.selected.slice();
                if (lock) this.includeLocked();
                this.movingIndices = this.moving.map((item)=>this.items.indexOf(item));
                return true;
            }
            this.select([]);
        }
        return false;
    }
    finishSelection(line, prefs) {
        const box = bounds([
            line
        ]);
        const tap = Math.max(box[2] - box[0], box[3] - box[1]) * this.displayScale < 8;
        const selected = [];
        for(let i = this.items.length - 1; i >= 0; i--){
            const item = this.items[i];
            if (!prefs.targets[item.category]) continue;
            if (tap) {
                if (item.boxed ? contains(bounds([
                    item
                ]), this.origin, 2 / this.displayScale) : touches(item, this.origin, this.origin, 6 / this.displayScale)) {
                    selected.push(item);
                    break;
                }
            } else if (item.boxed ? inside({
                x: (item.left + item.right) / 2,
                y: (item.top + item.bottom) / 2
            }, line.points) : item.points.some((p)=>inside(p, line.points)) || line.points.some((p, j)=>j > 0 && touches(item, line.points[j - 1], p, 0))) {
                selected.unshift(item);
            }
        }
        this.select(selected);
    }
    resizeSelection(factor, lock) {
        if (!this.selected.length || factor === 1) return false;
        this.endStroke();
        this.moving = this.selected.slice();
        if (lock) this.includeLocked();
        this.movingIndices = this.moving.map((item)=>this.items.indexOf(item));
        const box = bounds(this.selected);
        this.resizing = true;
        this.origin = {
            x: box[2],
            y: box[3]
        };
        const changed = this.transformSelection({
            x: box[0] + (box[2] - box[0]) * factor,
            y: box[1] + (box[3] - box[1]) * factor
        });
        this.endStroke();
        return changed;
    }
    transformSelection(p) {
        if (!this.recorded) this.record();
        this.recorded = true;
        const box = bounds(this.moving);
        const maxX = this.width / this.scale, maxY = this.paperHeight / this.scale;
        let dx = Math.max(-box[0], Math.min(p.x - this.origin.x, maxX - box[2]));
        let dy = Math.max(-box[1], Math.min(p.y - this.origin.y, maxY - box[3]));
        let factor = 1;
        if (this.resizing) {
            const focus = bounds(this.moving.slice(0, this.selected.length));
            const fw = focus[2] - focus[0], fh = focus[3] - focus[1];
            const delta = ((p.x - this.origin.x) * fw + (p.y - this.origin.y) * fh) / Math.max(1, fw * fw + fh * fh);
            const minimum = Math.min(1, 6 / (this.scale * Math.max(fw, fh)));
            const limit = Math.min((maxX - focus[0]) / (box[2] - focus[0]), (maxY - focus[1]) / (box[3] - focus[1]), focus[0] > box[0] ? focus[0] / (focus[0] - box[0]) : Infinity, focus[1] > box[1] ? focus[1] / (focus[1] - box[1]) : Infinity);
            factor = Math.min(Math.max(1, limit), Math.max(minimum, 1 + delta));
            dx = focus[0] * (1 - factor);
            dy = focus[1] * (1 - factor);
        }
        for(let i = 0; i < this.moving.length; i++){
            const next = this.moving[i].transform(dx, dy, factor);
            this.items[this.movingIndices[i]] = next;
            if (i < this.selected.length) this.selected[i] = next;
        }
        this.redraw();
        return true;
    }
    extendDiagram(line, point, prefs) {
        if (this.shape !== '智能') {
            const direction = this.shape === '直线' || this.shape === '箭头' || this.shape === '折线';
            this.endSnap = snapPoint(point, this.origin, this.items, prefs, this.displayScale, direction);
            line.add(this.endSnap.point);
            return;
        }
        if (this.pausedAt && distanceSquared(point, this.pausedAt, this.pausedAt) < 16 / (this.displayScale * this.displayScale)) return;
        this.pausedAt = point;
        this.pausedFigure = null;
        line.add(point);
        if (!prefs.pauseShape) return;
        if (this.recognitionTimer !== -1) clearTimeout(this.recognitionTimer);
        this.recognitionTimer = setTimeout(()=>{
            this.recognitionTimer = -1;
            if (this.drawing !== line) return;
            this.pausedFigure = shapeOf(line, '智能');
            this.redraw();
        }, 360);
    }
    finishDiagram(line, prefs) {
        const diagram = this.pausedFigure || shapeOf(line, this.shape);
        if (diagram.figure === '直线' || diagram.figure === '箭头') {
            if (this.shape === '智能') {
                const first = snapPoint(diagram.points[0], null, this.items, prefs, this.displayScale, false);
                const last = snapPoint(diagram.points[1], first.point, this.items, prefs, this.displayScale, true);
                this.startSnap = first;
                this.endSnap = last;
                const raw = line.copyStyle();
                raw.add(first.point);
                raw.add(last.point);
                return this.commitDiagram(shapeOf(raw, diagram.figure), prefs);
            }
        }
        return this.commitDiagram(diagram, prefs);
    }
    commitDiagram(diagram, prefs) {
        if (Math.max(diagram.right - diagram.left, diagram.bottom - diagram.top) <= diagram.width + 0.1) return false;
        diagram.figureId = this.nextFigure++;
        if (prefs.assist && prefs.anchorLock) {
            if (this.startSnap && this.startSnap.owner) diagram.linked.push(this.startSnap.owner);
            if (this.endSnap && this.endSnap.owner && !diagram.linked.includes(this.endSnap.owner)) {
                diagram.linked.push(this.endSnap.owner);
            }
        }
        this.record();
        this.insert(diagram);
        return true;
    }
    pressureHold(prefs) {
        if (!this.pendingTip) return false;
        this.pendingTip = false;
        this.drawing = null;
        this.redraw();
        if (prefs.eraserMode === 2) {
            this.drawing = new InkItem(6, 1.5 / this.displayScale, accentColor(this.dark));
            this.drawing.add(this.origin);
            return false;
        }
        return this.erase(this.origin, this.origin, prefs.widths[5] / (2 * this.displayScale), prefs);
    }
    touch(event, tool, width, color, prefs, pressure) {
        const pen = event.sourceTool === SourceTool.Pen;
        if (!this.ctx || !this.width || !this.height || !pen && !prefs.fingers) return false;
        if (this.active >= 0 && !pen && this.fromPen) return false;
        if (event.type !== TouchType.Down && pen !== this.fromPen) return false;
        const shape = prefs.shape;
        const loop = tool === 5 && prefs.eraserMode === 2;
        const radius = width / (2 * this.displayScale);
        const input = event.changedTouches[0];
        if (event.type === TouchType.Cancel) {
            this.endStroke();
            return false;
        }
        if (!input) return false;
        const p = {
            x: Math.max(1, Math.min(this.width - 1, this.pageX(input.x))) / this.scale,
            y: Math.max(1, Math.min(this.paperHeight - 1, this.pageY(Math.min(this.height, Math.max(0, input.y))))) / this.scale,
            force: pressure > 0 ? pressure : event.type === TouchType.Down ? 0.55 : this.previous.force ?? 0.55
        };
        if (event.type === TouchType.Down) {
            this.endStroke();
            this.active = input.id;
            this.fromPen = pen;
            this.origin = p;
            this.previous = p;
            this.shape = shape;
            if (tool === 8 && shape !== '智能') {
                this.startSnap = snapPoint(p, null, this.items, prefs, this.displayScale, false);
                this.origin = this.startSnap.point;
            }
            if (tool === 6 && this.beginSelection(p, prefs.assist && prefs.anchorLock)) return false;
            if (tool === 5 && !loop) return this.erase(p, p, radius, prefs);
            const line = loop || tool === 6 ? new InkItem(6, (loop ? 1.5 : width) / this.displayScale, accentColor(this.dark)) : new InkItem(tool, width / this.scale, color);
            if (tool === 2) {
                line.nib = prefs.nib;
                if (line.nib === 2) line.width *= 1.75;
                if (line.nib === 3) line.width *= 3.6;
            }
            line.opacity = prefs.opacity[tool] ?? 1;
            if (tool === 12) line.laserPoint = prefs.laserPoint;
            line.add(this.origin);
            this.drawing = line;
            if (loop || tool === 6 || tool === 8 || tool === 12) {
                this.redraw();
                return false;
            }
            if (pen && prefs.pressureEraser && isBrush(tool)) {
                this.pendingTip = true;
                paint(this.ctx, line, this.dark);
                return false;
            }
            this.record();
            this.insert(line);
            if (this.items[this.items.length - 1] === line && !this.lasers.length) {
                paint(this.ctx, line, this.dark);
            } else {
                this.redraw();
            }
            return true;
        }
        if (this.active !== input.id) return false;
        let changed = false;
        const line = this.drawing;
        if (line && this.pendingTip) {
            if (event.type !== TouchType.Up && distanceSquared(p, this.origin, this.origin) < 16 / (this.displayScale * this.displayScale)) {
                if (pressure > 0) this.origin.force = pressure;
                return false;
            }
            this.pendingTip = false;
            this.record();
            this.insert(line);
            changed = true;
            if (p.x === this.previous.x && p.y === this.previous.y) this.redraw();
        }
        if (p.x !== this.previous.x || p.y !== this.previous.y) {
            if (this.moving.length) {
                const jitter = 3 / this.displayScale;
                if (this.recorded || distanceSquared(p, this.origin, this.origin) >= jitter * jitter) {
                    changed = this.transformSelection(p);
                }
            } else if (line) {
                if (tool === 6 && prefs.rectangle) {
                    const rect = new InkItem(6, line.width, line.color);
                    for (const corner of rectangle(this.origin, p))rect.add(corner);
                    this.drawing = rect;
                } else if (tool === 8) this.extendDiagram(line, p, prefs);
                else if (tool === 12 && line.laserPoint) line.points[0] = p;
                else line.add(p);
                if (tool === 2 && line.nib < 2 && line.opacity === 1 && this.items[this.items.length - 1] === line && !this.lasers.length) {
                    paint(this.ctx, line, this.dark, line.points.length - 2);
                } else {
                    this.redraw();
                }
            } else if (tool === 5) {
                changed = this.erase(this.previous, p, radius, prefs);
            }
            this.previous = p;
        }
        if (event.type === TouchType.Up) {
            if (line && tool === 8 && line.points.length > 1) {
                changed = this.finishDiagram(line, prefs);
            }
            if (!this.recorded && !this.resizing && this.moving.length === 1 && this.moving[0].tool === 7) {
                this.onTextTap(this.moving[0].text);
            }
            if (this.drawing && tool === 6) this.finishSelection(this.drawing, prefs);
            if (line && loop && line.points.length >= 3) {
                changed = this.erase(this.origin, p, radius, prefs, line.points);
            }
            this.endStroke();
        }
        return changed;
    }
    png(density, dark = false) {
        const pages = this.sheets.filter((page)=>page.items.length > 0);
        if (!pages.length) return '';
        const boxes = pages.map((page)=>bounds(page.items));
        let w = 0, h = 0;
        for (const box of boxes){
            w = Math.max(w, box[2] - box[0] + 32);
            h += box[3] - box[1] + 32;
        }
        const ratio = Math.min(2, 2048 / Math.max(w, h)) / density;
        const width = Math.ceil(w * ratio), height = Math.ceil(h * ratio);
        const canvas = document.createElement('canvas');
        canvas.width = width;
        canvas.height = height;
        const ctx = canvas.getContext('2d');
        ctx.fillStyle = dark ? '#252B2C' : '#FFFFFF';
        ctx.fillRect(0, 0, width + 1, height + 1);
        ctx.scale(ratio, ratio);
        let top = 16;
        for(let i = 0; i < pages.length; i++){
            const box = boxes[i];
            ctx.save();
            ctx.translate(16 - box[0], top - box[1]);
            replay(ctx, pages[i].items, dark);
            ctx.restore();
            top += box[3] - box[1] + 32;
        }
        const url = canvas.toDataURL('image/png');
        if (!url.startsWith('data:image/png;base64,iVBOR')) throw new Error('PNG export failed');
        return url;
    }
}
const RAINBOW = [
    '#F5CE06',
    '#FF9400',
    '#F45112',
    '#FF164D',
    '#D80F87',
    '#A425D5',
    '#5836E4',
    '#0059EF',
    '#007CFF',
    '#009CED',
    '#00BFD2',
    '#08B79C',
    '#03B86C',
    '#3BB743',
    '#8FC228',
    '#C7CF08'
];
function disc(ctx, x, y, radius, fill) {
    ctx.beginPath();
    ctx.arc(x, y, radius, 0, Math.PI * 2);
    ctx.fillStyle = fill;
    ctx.fill();
}
function ring(ctx, x, y, radius) {
    ctx.beginPath();
    ctx.arc(x, y, radius, 0, 2 * Math.PI);
    ctx.stroke();
}
function colorPicker(ctx, color) {
    ctx.lineWidth = 7;
    ctx.lineCap = 'butt';
    for(let i = 0; i < RAINBOW.length; i++){
        const a = i * Math.PI / 8 - Math.PI / 2;
        const b = a + Math.PI / 8;
        const gradient = ctx.createLinearGradient(12 * Math.cos(a), 12 * Math.sin(a), 12 * Math.cos(b), 12 * Math.sin(b));
        gradient.addColorStop(0, RAINBOW[i]);
        gradient.addColorStop(1, RAINBOW[(i + 1) % RAINBOW.length]);
        ctx.beginPath();
        ctx.arc(0, 0, 12, a - 0.012, b + 0.012);
        ctx.strokeStyle = gradient;
        ctx.stroke();
    }
    disc(ctx, 0, 0, 7.5, color);
}
function roundedSquare(ctx, inset) {
    const end = 24 - inset;
    ctx.moveTo(inset + 2, inset);
    ctx.lineTo(end - 2, inset);
    ctx.quadraticCurveTo(end, inset, end, inset + 2);
    ctx.lineTo(end, end - 2);
    ctx.quadraticCurveTo(end, end, end - 2, end);
    ctx.lineTo(inset + 2, end);
    ctx.quadraticCurveTo(inset, end, inset, end - 2);
    ctx.lineTo(inset, inset + 2);
    ctx.quadraticCurveTo(inset, inset, inset + 2, inset);
    ctx.closePath();
}
function drawNib(ctx, nib, ink) {
    ctx.strokeStyle = ink;
    ctx.fillStyle = ink;
    ctx.lineWidth = 1.45;
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';
    ctx.beginPath();
    if (nib === 1) {
        ctx.moveTo(0, -10);
        ctx.lineTo(-5, 0);
        ctx.lineTo(-4, 5);
        ctx.lineTo(4, 5);
        ctx.lineTo(5, 0);
        ctx.closePath();
        ctx.moveTo(0, -9);
        ctx.lineTo(0, -2);
        ctx.stroke();
        disc(ctx, 0, -1, 1.1, ink);
        ctx.strokeRect(-5, 6, 10, 4);
    } else if (nib === 3) {
        ctx.moveTo(-5.5, 4);
        ctx.bezierCurveTo(-7, -3, -3, -6, 0, -10);
        ctx.bezierCurveTo(0, -5, 9, -5, 5.5, 4);
        ctx.closePath();
        ctx.fill();
        ctx.strokeRect(-5.5, 4, 11, 5);
    } else {
        ctx.moveTo(-5.5, 10);
        ctx.lineTo(-4, 0);
        ctx.lineTo(0, -10);
        ctx.lineTo(4, 0);
        ctx.lineTo(5.5, 10);
        ctx.closePath();
        ctx.moveTo(-4, 0);
        ctx.lineTo(4, 0);
        ctx.moveTo(-4.5, nib === 2 ? 5 : 2);
        ctx.lineTo(4.5, nib === 2 ? 5 : 2);
        ctx.stroke();
        if (nib === 2) {
            ctx.beginPath();
            ctx.moveTo(-4, 0);
            ctx.lineTo(0, -10);
            ctx.lineTo(4, 0);
            ctx.fill();
        } else disc(ctx, 0, -8.5, 1.35, ink);
    }
}
function drawIcon(ctx, index, color, ink, weight, nib = 0) {
    if (index === 2) {
        drawNib(ctx, nib, ink);
        return;
    }
    if (index === 14) {
        colorPicker(ctx, color);
        return;
    }
    ctx.translate(-12, -12);
    ctx.strokeStyle = ink;
    ctx.lineWidth = 1.35;
    ctx.lineJoin = 'round';
    ctx.lineCap = 'round';
    ctx.beginPath();
    switch(index){
        case 0:
            for(let i = 0; i < 4; i++)disc(ctx, 6.5 + i % 2 * 11, i < 2 ? 6.5 : 17.5, 1.8, ink);
            return;
        case 1:
            ctx.moveTo(6, 6);
            ctx.lineTo(3, 9);
            ctx.lineTo(16, 9);
            ctx.bezierCurveTo(22, 9, 23, 19, 16, 19);
            ctx.lineTo(3, 19);
            ctx.moveTo(3, 9);
            ctx.lineTo(6, 12);
            break;
        case 3:
            ctx.fillStyle = ink;
            ctx.moveTo(8, 10);
            ctx.lineTo(12, 1);
            ctx.lineTo(16, 10);
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(7, 20);
            ctx.lineTo(7, 10);
            ctx.lineTo(12, 1);
            ctx.lineTo(17, 10);
            ctx.lineTo(17, 20);
            ctx.quadraticCurveTo(17, 22, 15, 22);
            ctx.lineTo(9, 22);
            ctx.quadraticCurveTo(7, 22, 7, 20);
            ctx.closePath();
            ctx.moveTo(7, 10);
            ctx.lineTo(17, 10);
            ctx.moveTo(9, 7);
            ctx.lineTo(15, 7);
            ctx.moveTo(10, 12);
            ctx.lineTo(10, 20);
            ctx.moveTo(14, 12);
            ctx.lineTo(14, 20);
            break;
        case 4:
            disc(ctx, 12, 5, 2.5, '#F7D566');
            ctx.beginPath();
            ctx.moveTo(5, 22);
            ctx.lineTo(5, 18);
            ctx.lineTo(9.5, 7);
            ctx.lineTo(9.5, 4);
            ctx.quadraticCurveTo(12, 0, 14.5, 4);
            ctx.lineTo(14.5, 7);
            ctx.lineTo(19, 18);
            ctx.lineTo(19, 22);
            ctx.closePath();
            ctx.moveTo(5, 18);
            ctx.lineTo(19, 18);
            ctx.moveTo(9.5, 7);
            ctx.lineTo(14.5, 7);
            break;
        case 5:
            ctx.save();
            ctx.setLineDash([
                1.4,
                2.2
            ]);
            ctx.moveTo(2, 16);
            ctx.bezierCurveTo(-1, 26, 27, 25, 21, 15);
            ctx.stroke();
            ctx.restore();
            ctx.beginPath();
            ctx.moveTo(3, 12);
            ctx.lineTo(13, 2);
            ctx.quadraticCurveTo(14, 1, 15, 2);
            ctx.lineTo(21, 8);
            ctx.quadraticCurveTo(22, 9, 21, 10);
            ctx.lineTo(11, 20);
            ctx.quadraticCurveTo(10, 21, 9, 20);
            ctx.lineTo(3, 14);
            ctx.quadraticCurveTo(2, 13, 3, 12);
            ctx.closePath();
            ctx.moveTo(6, 9);
            ctx.lineTo(14, 17);
            break;
        case 6:
            ctx.setLineDash([
                3,
                4
            ]);
            roundedSquare(ctx, 3);
            break;
        case 7:
            ring(ctx, 3, 12, 2);
            ring(ctx, 21, 12, 2);
            ctx.beginPath();
            ctx.moveTo(3, 10);
            ctx.lineTo(3, 5);
            ctx.quadraticCurveTo(3, 3, 5, 3);
            ctx.lineTo(19, 3);
            ctx.quadraticCurveTo(21, 3, 21, 5);
            ctx.lineTo(21, 10);
            ctx.moveTo(21, 14);
            ctx.lineTo(21, 19);
            ctx.quadraticCurveTo(21, 21, 19, 21);
            ctx.lineTo(5, 21);
            ctx.quadraticCurveTo(3, 21, 3, 19);
            ctx.lineTo(3, 14);
            ctx.moveTo(8, 10);
            ctx.lineTo(8, 8);
            ctx.lineTo(16, 8);
            ctx.lineTo(16, 10);
            ctx.moveTo(12, 8);
            ctx.lineTo(12, 17);
            ctx.moveTo(10, 17);
            ctx.lineTo(14, 17);
            break;
        case 8:
            disc(ctx, 8, 16, 6, '#000000');
            ring(ctx, 8, 16, 6);
            ctx.beginPath();
            ctx.moveTo(8, 7);
            ctx.lineTo(8, 5);
            ctx.quadraticCurveTo(8, 3, 10, 3);
            ctx.lineTo(21, 3);
            ctx.quadraticCurveTo(23, 3, 23, 5);
            ctx.lineTo(23, 16);
            ctx.quadraticCurveTo(23, 18, 21, 18);
            ctx.lineTo(17, 18);
            break;
        case 9:
            disc(ctx, 8, 9, 1.6, ink);
            ctx.beginPath();
            roundedSquare(ctx, 3);
            ctx.moveTo(3, 17);
            ctx.lineTo(11, 11);
            ctx.quadraticCurveTo(13, 10, 15, 11);
            ctx.lineTo(21, 16);
            break;
        case 10:
            ctx.arc(12, 12, 10, Math.PI / 2, 2 * Math.PI);
            ctx.closePath();
            ctx.moveTo(12, 22);
            ctx.quadraticCurveTo(10, 10, 22, 12);
            break;
        case 12:
            ctx.fillStyle = '#FF334E';
            ctx.moveTo(2, 17);
            ctx.lineTo(6, 13);
            ctx.lineTo(12, 18);
            ctx.lineTo(7, 23);
            ctx.closePath();
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(2, 17);
            ctx.lineTo(11, 8);
            ctx.quadraticCurveTo(13, 6, 16, 9);
            ctx.quadraticCurveTo(18, 11, 16, 14);
            ctx.lineTo(8, 22);
            ctx.quadraticCurveTo(7, 23, 6, 22);
            ctx.lineTo(2, 18);
            ctx.closePath();
            ctx.moveTo(6, 13);
            ctx.lineTo(12, 18);
            ctx.moveTo(16, 4);
            ctx.lineTo(16, 2);
            ctx.moveTo(20, 5);
            ctx.lineTo(22, 3);
            ctx.moveTo(21, 9);
            ctx.lineTo(23, 9);
            break;
        case 13:
            ctx.strokeStyle = color;
            ctx.lineWidth = Math.max(1, Math.min(5, weight * 0.65));
            ctx.moveTo(4, 13);
            ctx.bezierCurveTo(9, 10, 17, 4, 12, 12);
            ctx.bezierCurveTo(7, 20, 13, 19, 20, 11);
            break;
        default:
            return;
    }
    ctx.stroke();
}
function drawOption(ctx, tool, index, ink, weight) {
    ctx.lineWidth = 1.45;
    ctx.strokeStyle = ink;
    ctx.fillStyle = ink;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    if (tool === 2) {
        drawNib(ctx, index, ink);
        return;
    }
    if (tool === 0) {
        if (index === 0) {
            for(let y = -8; y <= 8; y += 8){
                ctx.moveTo(-9, y);
                ctx.lineTo(-8, y);
                ctx.moveTo(-4, y);
                ctx.lineTo(9, y);
            }
        } else {
            ctx.translate(-12, -12);
            roundedSquare(ctx, 3);
            for(let x = 3; x <= 15; x += 6){
                ctx.moveTo(x, 21);
                ctx.lineTo(21, x);
                if (x > 3) {
                    ctx.moveTo(3, x);
                    ctx.lineTo(x, 3);
                }
            }
        }
    } else if (tool === 5 && index === 3) {
        ctx.moveTo(-8, 10);
        ctx.lineTo(-7, -3);
        ctx.lineTo(-2, -3);
        ctx.lineTo(-2, -9);
        ctx.quadraticCurveTo(0, -13, 2, -9);
        ctx.lineTo(2, -3);
        ctx.lineTo(7, -3);
        ctx.lineTo(8, 10);
        ctx.closePath();
        ctx.moveTo(-7, 1);
        ctx.lineTo(7, 1);
        ctx.moveTo(-3, 10);
        ctx.lineTo(-3, 5);
        ctx.moveTo(3, 10);
        ctx.lineTo(3, 5);
    } else if (tool === 5) {
        ctx.scale(0.72 + index * 0.14, 0.72 + index * 0.14);
        drawIcon(ctx, tool, ink, ink, weight);
        return;
    } else {
        const half = Math.min(7, 3 + weight * (tool === 4 ? 0.14 : 0.65));
        ctx.moveTo(-half, 10);
        ctx.lineTo(-half, -2);
        ctx.lineTo(0, -10);
        ctx.lineTo(half, -2);
        ctx.lineTo(half, 10);
        ctx.closePath();
        ctx.moveTo(-half, -2);
        ctx.lineTo(half, -2);
        ctx.moveTo(-half, 6);
        ctx.lineTo(half, 6);
        if (tool === 3 || tool === 4 || weight > 3) {
            ctx.fillStyle = tool === 4 ? '#E9BC36' : ink;
            ctx.fillRect(-half + 1, -2, half * 2 - 2, 7);
        }
    }
    ctx.stroke();
}
var Action = /*#__PURE__*/ function(Action) {
    Action[Action["Finger"] = 20] = "Finger";
    Action[Action["Wheel"] = 21] = "Wheel";
    Action[Action["Dropper"] = 22] = "Dropper";
    Action[Action["Free"] = 23] = "Free";
    Action[Action["Point"] = 24] = "Point";
    Action[Action["Stroke"] = 25] = "Stroke";
    Action[Action["Star"] = 26] = "Star";
    Action[Action["Trail"] = 27] = "Trail";
    return Action;
}(Action || {});
function line(ctx, pts) {
    ctx.moveTo(pts[0], pts[1]);
    for(let i = 2; i < pts.length; i += 2)ctx.lineTo(pts[i], pts[i + 1]);
}
function drawDiagram(ctx, kind, ink) {
    ctx.strokeStyle = ink;
    ctx.fillStyle = ink;
    ctx.lineWidth = 1.5;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    if (kind === '折线') line(ctx, [
        -9,
        5,
        -3,
        -5,
        3,
        5,
        9,
        -5
    ]);
    else if (kind === '弧线') {
        ctx.moveTo(-10, 5);
        ctx.quadraticCurveTo(0, -16, 10, 5);
    } else if (kind === '箭头') {
        line(ctx, [
            -10,
            0,
            5,
            0
        ]);
        ctx.stroke();
        ctx.beginPath();
        line(ctx, [
            4,
            -4,
            11,
            0,
            4,
            4
        ]);
        ctx.fill();
        return;
    } else if (kind === '直线') line(ctx, [
        -10,
        0,
        10,
        0
    ]);
    else {
        const raw = new InkItem(8, 1.45, ink);
        const halfHeight = kind === '椭圆' || kind === '矩形' ? 6 : 9;
        raw.add({
            x: -9,
            y: 0 - halfHeight
        });
        raw.add({
            x: 9,
            y: halfHeight
        });
        paint(ctx, shapeOf(raw, kind), false);
        return;
    }
    ctx.stroke();
}
function extra(ctx, id, ink) {
    ctx.translate(-12, -12);
    ctx.strokeStyle = ink;
    ctx.lineWidth = 1.55;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    switch(id){
        case 27:
            {
                const fade = ctx.createLinearGradient(2, 0, 22, 0);
                fade.addColorStop(0, ink);
                fade.addColorStop(1, '#8B929930');
                ctx.strokeStyle = fade;
                ctx.lineWidth = 5;
                ctx.moveTo(3, 14);
                ctx.bezierCurveTo(20, 1, 4, 25, 21, 11);
                break;
            }
        case 20:
            line(ctx, [
                10,
                12,
                10,
                4
            ]);
            ctx.bezierCurveTo(10, 1, 14, 1, 14, 4);
            line(ctx, [
                14,
                4,
                14,
                10,
                19,
                11,
                20,
                14,
                18,
                21,
                10,
                21,
                4,
                15
            ]);
            ctx.quadraticCurveTo(2, 11, 6, 12);
            ctx.lineTo(10, 14);
            break;
        case 22:
            line(ctx, [
                3,
                21,
                4,
                17,
                14,
                7,
                17,
                10,
                7,
                20,
                3,
                21
            ]);
            line(ctx, [
                12,
                5,
                19,
                12
            ]);
            ctx.stroke();
            ctx.beginPath();
            ctx.lineWidth = 5;
            line(ctx, [
                16,
                8,
                20,
                4
            ]);
            break;
        case 23:
            ctx.setLineDash([
                2.5,
                3
            ]);
            ctx.arc(12, 12, 9.5, 0, Math.PI * 2);
            break;
        case 25:
        case 24:
            line(ctx, [
                3,
                13,
                14,
                2,
                22,
                10,
                12,
                20,
                9,
                20,
                3,
                14,
                3,
                13
            ]);
            line(ctx, [
                7,
                9,
                15,
                17
            ]);
            if (id === 24) line(ctx, [
                12,
                23,
                18,
                23
            ]);
            break;
        case 26:
            for(let i = 0; i < 10; i++){
                const a = (i * 36 - 90) * Math.PI / 180;
                const r = i % 2 === 0 ? 11 : 5.7;
                if (!i) ctx.moveTo(12, 1);
                else ctx.lineTo(12 + r * Math.cos(a), 12 + r * Math.sin(a));
            }
            ctx.closePath();
            break;
        default:
            ctx.arc(12, 16, 9, Math.PI, Math.PI * 2);
            ctx.stroke();
            for(let i = 0; i < 3; i++)disc(ctx, 6 + i * 6, i === 1 ? 10 : 13, 1.4, ink);
            return;
    }
    ctx.stroke();
}
class InkGlyph {
    code = 0;
    dark = false;
    tint = '';
    weight = 2;
    nib = 0;
    diagram = '直线';
    marked = false;
    ctx = null;
    redraw() {
        const ctx = this.ctx;
        const ink = this.tint || (this.dark ? '#F2F4F6' : '#111319');
        ctx.clearRect(0, 0, 24, 24);
        ctx.save();
        ctx.translate(12, 12);
        if (this.code === 15) ctx.scale(-1, 1);
        if (this.code === 14) ctx.scale(0.73, 0.73);
        if (this.code === 8 && this.diagram !== '智能') drawDiagram(ctx, this.diagram, ink);
        else if (this.code >= 20) extra(ctx, this.code, ink);
        else drawIcon(ctx, this.code === 15 ? 1 : this.code, ink, ink, this.weight, this.nib);
        ctx.restore();
        if (this.marked) {
            ctx.beginPath();
            if (this.code === 26) {
                ctx.save();
                ctx.translate(12, 12);
                extra(ctx, this.code, '#EEAC24');
                ctx.fillStyle = '#EEAC24';
                ctx.fill();
                ctx.restore();
            } else {
                ctx.strokeStyle = ink;
                ctx.lineWidth = 1.7;
                line(ctx, [
                    2,
                    2,
                    22,
                    22
                ]);
                ctx.stroke();
            }
        }
    }
}
const DEG = Math.PI / 180;
const RADIUS = 155;
const CENTER = 202;
const WIDTH = 404;
const HEIGHT = 396;
const EXPAND = 99;
const OPTION = 100;
const CLEAR = 3;
function fit(width, height) {
    return Math.max(0.01, Math.min(1.2, width / WIDTH, height / HEIGHT));
}
function origin(point, extent, size, scale) {
    const room = Math.max(0, extent - size * scale);
    return point < 0 ? room / 2 : Math.max(0, Math.min(room, point - CENTER * scale));
}
function presets(tool) {
    if (tool === 2) return [
        0,
        1,
        2,
        3
    ];
    if (tool === 3) return [
        1.4,
        3
    ];
    if (tool === 4) return [
        9,
        16,
        28
    ];
    if (tool === 5) return [
        10,
        16,
        20,
        0
    ];
    return [
        0,
        0
    ];
}
class WheelSlot {
    id;
    x;
    y;
    constructor(id, x, y){
        this.id = id;
        this.x = x;
        this.y = y;
    }
}
class InkWheel {
    boardWidth = 0;
    boardHeight = 0;
    anchorX = -1;
    anchorY = -1;
    selected = 2;
    color = '#142523';
    nib = 0;
    weight = 2.2;
    dark = false;
    canUndo = false;
    canRedo = false;
    guides = false;
    reducedMotion = false;
    onTool = ()=>{};
    onQuick = ()=>{};
    onNib = ()=>{};
    onPreset = ()=>{};
    onGuides = ()=>{};
    onClear = ()=>{};
    onDismiss = ()=>{};
    ctx = null;
    wheelAnimator = null;
    slots = [];
    full = 0;
    nested = 0;
    trimmed = 0;
    submenu = 0;
    pointer = -1;
    startX = 0;
    startY = 0;
    startIndex = -1;
    startTime = 0;
    startFull = 0;
    dragged = false;
    held = false;
    holdTimer = -1;
    slide = 0;
    ready = false;
    aboutToAppear() {
        this.trimmed = this.selected === 5 ? 1 : 0;
    }
    aboutToDisappear() {
        this.ready = false;
        this.cancelHold();
        this.stopMotion();
    }
    stopMotion() {
        const motion = this.wheelAnimator;
        this.wheelAnimator = null;
        motion?.cancel();
    }
    cancelHold() {
        if (this.holdTimer !== -1) clearTimeout(this.holdTimer);
        this.holdTimer = -1;
    }
    scaleFactor() {
        return fit(this.boardWidth, this.boardHeight);
    }
    band(radius, first, last, alpha) {
        const ctx = this.ctx;
        ctx.save();
        ctx.globalAlpha = alpha;
        ctx.shadowBlur = 23;
        ctx.shadowOffsetY = 3;
        ctx.shadowColor = this.dark ? 'rgba(0,0,0,0.38)' : 'rgba(0,0,0,0.22)';
        ctx.lineCap = 'round';
        ctx.strokeStyle = this.dark ? '#303336' : '#FFFFFF';
        ctx.lineWidth = 40;
        ctx.beginPath();
        ctx.arc(0, 0, radius, (180 + first) * DEG, (180 + last + 0.001) * DEG);
        ctx.stroke();
        ctx.restore();
    }
    icon(id, radius, angle, alpha, active, size = 0) {
        if (alpha <= 0) return;
        const ctx = this.ctx;
        const x = -radius * Math.cos(angle * DEG), y = -radius * Math.sin(angle * DEG);
        if (alpha >= 0.5) this.slots.push(new WheelSlot(id, x, y));
        const ink = active ? accentColor(this.dark) : this.dark ? '#F6F7F9' : '#171B20';
        ctx.save();
        ctx.translate(x, y);
        ctx.globalAlpha = alpha;
        if (active) disc(ctx, 0, 0, 16, selectionColor(this.dark));
        if (this.pointer >= 0 && !this.dragged && id === this.startIndex) {
            disc(ctx, 0, 0, 16, this.dark ? '#FFFFFF30' : '#00000016');
            ctx.scale(0.91, 0.91);
        }
        if (id === 1 && !this.canUndo) {
            if (this.canRedo) ctx.scale(-1, 1);
            else ctx.globalAlpha = 0.18 * alpha;
        }
        if (id >= OPTION) drawOption(ctx, this.submenu, id - OPTION, ink, size);
        else drawIcon(ctx, id, this.color, ink, this.weight, this.nib);
        ctx.restore();
    }
    divider(radius, angle) {
        const ctx = this.ctx;
        const x = -Math.cos(angle * DEG), y = -Math.sin(angle * DEG);
        ctx.beginPath();
        ctx.moveTo((radius - 12) * x, (radius - 12) * y);
        ctx.lineTo((radius + 12) * x, (radius + 12) * y);
        ctx.lineWidth = 0.55;
        ctx.strokeStyle = this.dark ? '#A3A6A9' : '#C6C9CE';
        ctx.stroke();
    }
    outerArc() {
        const values = presets(this.submenu);
        let first = -60;
        if (this.submenu === 2) first = -45;
        if (this.submenu === 3) first = -9;
        if (this.submenu === 4) first = 6;
        if (this.submenu === 5) first = 20;
        const last = first + 15 * (values.length - 1);
        const t = this.nested;
        const radius = RADIUS - 22 * (1 - t);
        this.band(radius, first, first + (last - first) * t, t);
        for(let i = 0; i < values.length; i++){
            const active = this.submenu === 0 ? i === 1 && this.guides : this.submenu === 2 ? i === this.nib : values[i] > 0 && Math.abs(this.weight - values[i]) < 0.05;
            const reveal = Math.max(0, Math.min(t, (t * (values.length - 1) - i + 0.75) / 0.75));
            this.icon(OPTION + i, radius, first + i * 15, reveal, active, values[i]);
        }
    }
    paint() {
        if (!this.ready) return;
        const ctx = this.ctx;
        const scale = this.scaleFactor();
        const t = this.full, n = this.nested, trim = this.trimmed;
        const radius = RADIUS - n * 50;
        const step = 15 + 6.5 * n + (180 / 11 - 15) * t;
        const first = -11.25 * (1 - t) - 56.25 * n + (15 + 7 * n) * trim;
        const last = 101.25 + 78.75 * t - 3.75 * n - (18 + 7 * n) * trim;
        this.slots = [];
        ctx.clearRect(0, 0, WIDTH * scale, HEIGHT * scale);
        ctx.save();
        ctx.scale(scale, scale);
        ctx.translate(CENTER, CENTER);
        if (n > 0) this.outerArc();
        this.band(radius, first, last, 1);
        this.divider(radius, first + step * 1.5);
        this.icon(0, radius, first, 1, n > 0 && this.submenu === 0);
        this.icon(1, radius, first + step, 1, false);
        const shortcuts = Math.max(0, 1 - t * 5 - trim * 2);
        const left = first + step * 1.5;
        const shortcutEdge = last - step * 1.5;
        const right = shortcuts > 0 ? Math.max(shortcutEdge, first + step * 5 + 7) : last + 8;
        if (shortcuts > 0.5 && this.slide === 0) {
            this.slots.push(new WheelSlot(EXPAND, -radius * Math.cos(shortcutEdge * DEG), -radius * Math.sin(shortcutEdge * DEG)));
        }
        ctx.save();
        ctx.beginPath();
        ctx.moveTo(0, 0);
        ctx.arc(0, 0, radius + 24, (180 + left) * DEG, (180 + right) * DEG);
        ctx.closePath();
        ctx.clip();
        for(let i = 2; i <= 12; i++){
            if (i > 10 && i < 12) continue;
            const angle = first + step * (i === 12 ? 11 : i) - this.slide;
            const margin = Math.min(angle - left, right - angle);
            if (margin <= -5) continue;
            const alpha = Math.min(1, (margin + 5) / 12);
            this.icon(i, radius, angle, alpha, i === this.selected);
        }
        ctx.restore();
        if (shortcuts > 0) {
            ctx.save();
            ctx.globalAlpha = shortcuts;
            this.divider(radius, shortcutEdge);
            ctx.restore();
            this.icon(13, radius, last - step, shortcuts, true);
            this.icon(14, radius, last, shortcuts, false);
        }
        ctx.restore();
    }
    settle(expanded, options, tool) {
        this.stopMotion();
        const full = expanded ? 1 : 0;
        const nested = options ? 1 : 0;
        const trimmed = !expanded && tool === 5 ? 1 : 0;
        const start = this.full, inner = this.nested, short = this.trimmed, shift = this.slide;
        if (this.reducedMotion || start === full && inner === nested && short === trimmed && shift === 0) {
            this.full = full;
            this.nested = nested;
            this.trimmed = trimmed;
            this.slide = 0;
            this.paint();
            return;
        }
        const motion = frameClock.createAnimator({
            duration: inner !== nested ? 285 : start !== full ? 325 : 230,
            easing: 'ease-out',
            delay: 0,
            fill: 'forwards',
            direction: 'normal',
            iterations: 1,
            begin: 0,
            end: 1
        });
        this.wheelAnimator = motion;
        motion.onFrame = (t)=>{
            if (this.wheelAnimator !== motion) return;
            this.full = start + (full - start) * t;
            this.nested = inner + (nested - inner) * t;
            this.trimmed = short + (trimmed - short) * t;
            this.slide = shift * (1 - t);
            this.paint();
        };
        motion.onFinish = ()=>{
            if (this.wheelAnimator !== motion) return;
            this.wheelAnimator = null;
            this.full = full;
            this.nested = nested;
            this.trimmed = trimmed;
            this.slide = 0;
            this.paint();
        };
        motion.play();
    }
    hit(x, y) {
        const dx = x / this.scaleFactor() - CENTER;
        const dy = y / this.scaleFactor() - CENTER;
        let best = 24 * 24, id = -1;
        for (const slot of this.slots){
            const d = (dx - slot.x) * (dx - slot.x) + (dy - slot.y) * (dy - slot.y);
            if (d < best) {
                best = d;
                id = slot.id;
            }
        }
        return id;
    }
    openOptions(tool) {
        if (tool !== 0 && tool !== this.selected) this.onQuick(tool);
        this.submenu = tool;
        this.settle(false, true, tool === 0 ? this.selected : tool);
    }
    chooseOption(index) {
        if (this.submenu === 0) {
            if (index === 1) this.onGuides();
            this.settle(index === 0, false, this.selected);
        } else if (this.submenu === 2) {
            this.onNib(index);
            this.settle(false, false, 2);
        } else if (this.submenu === 5 && index === CLEAR) {
            this.onClear();
        } else {
            const width = presets(this.submenu)[index];
            if (Math.abs(width - this.weight) < 0.05) {
                this.onTool(13);
                return;
            }
            this.onPreset(this.submenu, width);
            this.settle(false, false, this.submenu);
        }
    }
    chooseSlot(id) {
        if (id < 0) {
            if (this.nested > 0) this.settle(false, false, this.selected);
            else this.onDismiss();
            return;
        }
        if (id === EXPAND) {
            this.settle(true, false, this.selected);
            return;
        }
        if (id >= OPTION) {
            this.chooseOption(id - OPTION);
            return;
        }
        const tool = id;
        if (tool === 0) {
            if (this.nested > 0) this.settle(false, false, this.selected);
            else if (this.full > 0.5) this.openOptions(0);
            else this.settle(true, false, this.selected);
        } else if (tool === 1) {
            const redo = this.canRedo && (!this.canUndo || Date.now() - this.startTime >= 450);
            if (this.canUndo || redo) this.onQuick(redo ? 15 : 1);
        } else if (tool >= 2 && tool <= 5) {
            if (this.nested > 0 && this.submenu === tool) this.settle(false, false, this.selected);
            else if (tool === this.selected) this.openOptions(tool);
            else {
                this.onQuick(tool);
                this.settle(false, false, tool);
            }
        } else {
            this.onTool(tool);
        }
    }
    press(p) {
        this.pointer = p.id;
        this.startX = p.x;
        this.startY = p.y;
        this.startTime = Date.now();
        this.startIndex = this.hit(p.x, p.y);
        this.startFull = this.full;
        this.dragged = false;
        this.held = false;
        this.paint();
        if (this.startIndex === 0 || this.startIndex >= 2 && this.startIndex <= 5) {
            this.holdTimer = setTimeout(()=>{
                this.holdTimer = -1;
                if (this.pointer < 0 || this.dragged) return;
                this.held = true;
                this.openOptions(this.startIndex);
            }, 400);
        }
    }
    contact(event) {
        event.stopPropagation();
        const p = event.changedTouches[0];
        if (event.type === TouchType.Cancel) {
            this.cancelHold();
            this.pointer = -1;
            this.settle(this.startFull > 0.5, false, this.selected);
            return;
        }
        if (!p) return;
        if (event.type === TouchType.Down) {
            if (this.pointer < 0) this.press(p);
            return;
        }
        if (p.id !== this.pointer) return;
        const dx = p.x - this.startX, dy = p.y - this.startY;
        if (!this.dragged && dx * dx + dy * dy >= 36) {
            this.dragged = true;
            this.cancelHold();
        }
        if (this.dragged && !this.held && this.startIndex >= 0 && this.startIndex < OPTION && this.nested === 0 && !this.reducedMotion) {
            this.stopMotion();
            const travel = Math.sqrt(dx * dx + dy * dy) / this.scaleFactor();
            const fraction = Math.max(0, Math.min(1, (travel - 50) / 110));
            this.full = this.startFull + ((this.startFull < 0.5 ? 1 : 0) - this.startFull) * fraction;
            this.trimmed = this.selected === 5 ? 1 - this.full : 0;
            this.slide = this.startFull < 0.5 ? Math.min(32, travel * 0.55) * (1 - fraction) : 0;
            this.paint();
        }
        if (event.type !== TouchType.Up) return;
        this.cancelHold();
        this.pointer = -1;
        this.paint();
        if (this.held) {
            const landing = this.hit(p.x, p.y);
            if (this.dragged && landing >= OPTION) this.chooseOption(landing - OPTION);
        } else if (this.dragged) {
            if (this.startIndex >= 0 && this.startIndex < OPTION) {
                this.settle(this.startFull < 0.5, false, this.selected);
            }
        } else {
            this.chooseSlot(this.startIndex);
        }
    }
}

return {Tool,TOOL_NAMES,SHAPES,SNAP_NAMES,InkColor,hsvHex,LASER_COLORS,InkPreferences,InkPad,InkGlyph,InkWheel,Action,isBrush,minInkWidth,maxInkWidth,NIB_NAMES,ERASERS,TARGETS,origin,fit,WIDTH,HEIGHT}
})()
