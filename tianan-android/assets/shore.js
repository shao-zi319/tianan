// Generated from tianan-harmonyos by port.mjs
const Shore=(()=>{
class WordStroke {
    weight;
    points;
    constructor(weight, points){
        this.weight = weight;
        this.points = points;
    }
    draw(c) {
        c.lineWidth = this.weight;
        c.beginPath();
        c.moveTo(this.points[0], this.points[1]);
        for(let i = 2; i < this.points.length; i += 2)c.lineTo(this.points[i], this.points[i + 1]);
        c.stroke();
    }
}
const STROKES = [
    new WordStroke(22, [
        27,
        8,
        27,
        87
    ]),
    new WordStroke(21, [
        27,
        18,
        85,
        18,
        85,
        87
    ]),
    new WordStroke(17, [
        36,
        47,
        76,
        47
    ]),
    new WordStroke(19, [
        27,
        78,
        85,
        78
    ]),
    new WordStroke(21, [
        7,
        108,
        103,
        108
    ]),
    new WordStroke(22, [
        64,
        107,
        64,
        181
    ]),
    new WordStroke(20, [
        64,
        144,
        100,
        144
    ]),
    new WordStroke(21, [
        29,
        126,
        26,
        147,
        22,
        165,
        17,
        180,
        10,
        197
    ]),
    new WordStroke(22, [
        26,
        143,
        38,
        158,
        51,
        171,
        67,
        181,
        87,
        186,
        120,
        188,
        162,
        189,
        206,
        187
    ]),
    new WordStroke(21, [
        106,
        20,
        204,
        20
    ]),
    new WordStroke(22, [
        156,
        24,
        150,
        51
    ]),
    new WordStroke(21, [
        121,
        44,
        121,
        128
    ]),
    new WordStroke(21, [
        121,
        55,
        189,
        55,
        189,
        128
    ]),
    new WordStroke(21, [
        154,
        67,
        154,
        102,
        152,
        119,
        147,
        131,
        136,
        143,
        123,
        154,
        107,
        165
    ]),
    new WordStroke(21, [
        153,
        130,
        173,
        144,
        198,
        167
    ]),
    new WordStroke(26, [
        330,
        0,
        330,
        41
    ]),
    new WordStroke(24, [
        260,
        9,
        260,
        41,
        400,
        41
    ]),
    new WordStroke(26, [
        400,
        9,
        400,
        53
    ]),
    new WordStroke(24, [
        246,
        76,
        420,
        76
    ]),
    new WordStroke(26, [
        258,
        76,
        257,
        116,
        255,
        140,
        251,
        160,
        244,
        179,
        233,
        197
    ]),
    new WordStroke(23, [
        282,
        112,
        410,
        112
    ]),
    new WordStroke(22, [
        273,
        154,
        421,
        154
    ]),
    new WordStroke(26, [
        345,
        113,
        345,
        203
    ])
];
const SCALE = 0.273;
const COLORS = [
    '#E5FFF8',
    '#A4F5D9',
    '#FFDEAC',
    '#FFFFFF'
];
const CLOUD = [
    [],
    [],
    [],
    []
];
function ease(u) {
    const t = Math.min(1, Math.max(0, u));
    return t * t * (3 - 2 * t);
}
function sample(seed) {
    const n = Math.sin(seed * 12.9898 + 78.233) * 43758.5453;
    return n - Math.floor(n);
}
class WordParticle {
    x;
    y;
    dx;
    dy;
    bend;
    start;
    duration;
    size;
    constructor(x, y, seed){
        this.x = x;
        this.y = y;
        const angle = seed * 2.39996323;
        const distance = 0.14 + 0.86 * Math.sqrt(sample(seed + 1));
        this.dx = Math.cos(angle) * distance;
        this.dy = Math.sin(angle) * distance;
        this.bend = 0.23 + 0.42 * sample(seed + 2);
        this.start = 0.15 * sample(seed + 3);
        this.duration = 0.66 + 0.22 * sample(seed + 4) - this.start * 0.6;
        this.size = 3.5 + 6 * sample(seed + 5);
    }
    append(c, progress, centre, spread) {
        const u = ease((progress - this.start) / this.duration);
        const travel = (1 - u) * spread;
        const arc = u * this.bend;
        const x = centre + (this.x - centre) * u + travel * (this.dx - this.dy * arc);
        const y = 102 + (this.y - 102) * u + travel * (this.dy + this.dx * arc);
        const radius = this.size + (5.7 - this.size) * u;
        c.moveTo(x + radius, y);
        c.arc(x, y, radius, 0, Math.PI * 2);
    }
}
function seedCloud() {
    let seed = 0;
    for(let i = 0; i < STROKES.length; i++){
        const stroke = STROKES[i];
        const p = stroke.points;
        const rows = Math.round(stroke.weight / 10);
        for(let j = 2; j < p.length; j += 2){
            const dx = p[j] - p[j - 2], dy = p[j + 1] - p[j - 1];
            const length = Math.sqrt(dx * dx + dy * dy);
            if (length === 0) continue;
            const steps = Math.ceil(length / 10);
            for(let k = 0; k < steps; k++){
                const along = (k + 0.5) / steps;
                for(let row = 0; row < rows; row++){
                    const across = ((row + 0.5) / rows - 0.5) * stroke.weight / length;
                    const x = p[j - 2] + along * dx - across * dy;
                    const y = p[j - 1] + along * dy + across * dx;
                    const tint = sample(seed + 6);
                    const group = tint < 0.22 ? 0 : tint < 0.47 ? 1 : tint < 0.55 ? 2 : 3;
                    CLOUD[group].push(new WordParticle(x, y, seed));
                    seed++;
                }
            }
        }
    }
}
function drawShoreWord(c, progress, centreX, spread, opacity) {
    if (progress <= 0) return;
    c.save();
    c.translate(60, -30);
    c.scale(SCALE, SCALE);
    const solid = ease((progress - 0.76) / 0.24);
    if (progress < 1) {
        if (CLOUD[0].length === 0) seedCloud();
        const centre = (centreX - 60) / SCALE;
        for(let i = 0; i < CLOUD.length; i++){
            const group = CLOUD[i];
            c.globalAlpha = opacity * ease((progress - i * 0.018) / 0.16) * (1 - solid);
            c.fillStyle = COLORS[i];
            c.beginPath();
            for(let j = 0; j < group.length; j++)group[j].append(c, progress, centre, spread / SCALE);
            c.fill();
        }
    }
    if (solid > 0) {
        c.globalAlpha = opacity * solid;
        c.strokeStyle = '#FFFFFF';
        c.lineCap = 'butt';
        c.lineJoin = 'miter';
        for(let i = 0; i < STROKES.length; i++)STROKES[i].draw(c);
    }
    c.restore();
}
function phase(t, start, end) {
    const u = Math.max(0, Math.min(1, (t - start) / (end - start)));
    return u * u * (3 - 2 * u);
}
function mix(a, b, t) {
    return a + (b - a) * t;
}
function ramp(u) {
    return u * u * u * (1 - 0.5 * u);
}
function glide(t, start, end) {
    if (t <= start) return 0;
    if (t >= end) return 1;
    const u = (t - start) / (end - start);
    const rise = 0.29, fall = 0.55;
    const speed = 1 / (1 - (rise + fall) / 2);
    if (u < rise) return speed * rise * ramp(u / rise);
    if (u > 1 - fall) return 1 - speed * fall * ramp((1 - u) / fall);
    return speed * (u - rise / 2);
}
function sheetLift(t) {
    return glide(t, 0.49, 1);
}
const LOGO_MS = 1490;
const LOGO_END = 0.405;
function launchProgress(t, duration) {
    if (t >= 1) return 1;
    const ms = t * duration;
    if (ms <= LOGO_MS) return LOGO_END * ms / LOGO_MS;
    return LOGO_END + (1 - LOGO_END) * (ms - LOGO_MS) / (duration - LOGO_MS);
}
const TIDE = [
    '#075565',
    '#05777D',
    '#11A69C',
    '#43D2B5',
    '#96EBCB',
    '#FFDCAC'
];
const FOAM = [
    '#087E80',
    '#13AA9E',
    '#5BD8BA',
    '#A1F0D8',
    '#FFDEB6'
];
const OVERLAP = 36;
class ShoreArt {
    ctx = null;
    angle = 0;
    swell(delay) {
        return Math.sin(this.angle + delay) - Math.sin(delay);
    }
    sea(w, h, intro, turn) {
        const c = this.ctx;
        const opening = glide(intro, 0.388, 0.81);
        const bottom = h + OVERLAP;
        c.fillStyle = '#007B71';
        c.fillRect(0, 0, w, h);
        if (opening === 0) return;
        c.save();
        c.beginPath();
        c.moveTo(0, bottom);
        c.lineTo(0, h * (1 - 1.88 * opening));
        c.bezierCurveTo(w * 0.31, h * (1.64 - 2.3 * opening), w * 0.74, h * (1.33 - 1.81 * opening), w, h * (1.72 - 1.8 * opening));
        c.lineTo(w, bottom);
        c.closePath();
        c.clip();
        const sky = c.createLinearGradient(0, 0, w, h * 0.6);
        sky.addColorStop(0, '#062E40');
        sky.addColorStop(1, '#054B52');
        c.fillStyle = sky;
        c.fillRect(0, 0, w, bottom);
        c.globalAlpha = 1 - phase(turn, 0.15, 0.63);
        for(let i = 0; i < TIDE.length; i++){
            const t = glide(intro, 0.426 + i * 0.015, 0.9 + i * 0.018);
            const rise = (1 - t) * 1.15;
            const offset = i * 0.069 - turn * 0.42;
            const lag = -0.075 * i;
            c.beginPath();
            c.moveTo(0, h * (0.18 + offset * 0.54 + rise * 0.55 + 0.017 * this.swell(lag + 1.4)));
            c.bezierCurveTo(w * (0.34 + 0.027 * this.swell(lag)), h * (0.57 + offset * 0.64 + rise * 1.25 + 0.041 * this.swell(lag + 0.4)), w * (0.65 + 0.025 * this.swell(lag - 0.5)), h * (-0.13 + offset + rise * 1.38 + 0.04 * this.swell(lag - 0.9)), w, h * (-0.06 + offset * 1.45 + rise * 1.8 + 0.02 * this.swell(lag - 2)));
            c.lineTo(w, bottom);
            c.lineTo(0, bottom);
            c.closePath();
            c.fillStyle = TIDE[i];
            c.fill();
        }
        c.globalAlpha = 1;
        const settle = glide(intro, 0.55, 0.98);
        c.beginPath();
        c.moveTo(0, h * (1.25 - 0.83 * settle - turn * 0.27 + 0.017 * this.swell(0.95)));
        c.bezierCurveTo(w * (0.34 + 0.027 * this.swell(-0.45)), h * (1.8 - 1.05 * settle - turn * 0.35 + 0.041 * this.swell(-0.05)), w * (0.65 + 0.025 * this.swell(-0.95)), h * (2.1 - 1.8 * settle - turn * 0.4 + 0.04 * this.swell(-1.35)), w, h * (2.2 - 1.69 * settle - turn * 0.42 + 0.02 * this.swell(-2.45)));
        c.lineTo(w, bottom);
        c.lineTo(0, bottom);
        c.closePath();
        c.fillStyle = sky;
        c.fill();
        c.restore();
    }
    registerWave(w, h, progress, side) {
        if (progress === 0) return;
        const c = this.ctx;
        const green = c.createLinearGradient(0, 0, w * 0.7, h);
        if (side) green.addColorStop(0.06, '#062E40');
        green.addColorStop(side ? 0.32 : 0, '#00978A');
        green.addColorStop(1, '#00645F');
        for(let i = 0; i <= FOAM.length; i++){
            const u = progress + (2.5 - i) * 0.19 * progress * (1 - progress);
            const d = 0.066 * i;
            const lag = -i * 0.08;
            const x = mix(-0.58, 0.69 - d + 0.018 * this.swell(lag), u);
            c.beginPath();
            c.moveTo(0, 0);
            c.lineTo(w * x, 0);
            c.bezierCurveTo(w * (x + 0.22), h * (0.38 + 0.04 * this.swell(lag - 0.8)), w * mix(-0.2, 1.11 - d * 0.6 + 0.035 * this.swell(lag - 1.9), u), h * mix(0.5, 0.02 + d + 0.03 * this.swell(lag - 2.5), u), w * mix(-0.03, 1.26 - d * 0.78, u), h);
            c.lineTo(w * mix(-0.03, 1.26 - d * 0.78, u), h + OVERLAP);
            c.lineTo(0, h + OVERLAP);
            c.closePath();
            if (i === FOAM.length) c.fillStyle = green;
            else c.fillStyle = FOAM[i];
            c.fill();
        }
    }
    mark(w, h, side, t, turn) {
        const c = this.ctx;
        const sun = glide(t, 0, 0.14);
        const word = glide(t, 0.145, 0.339);
        const dock = glide(t, LOGO_END, 0.925);
        const size = mix(52, side ? 35 : 29, dock);
        const x = mix(w / 2 - 36 * word, (side ? w * 0.059 : 26) + size / 2, dock);
        const y = mix(h / 2, side ? 54 : 38, dock);
        c.save();
        c.translate(x, y);
        c.scale(size / 96, size / 96);
        const opacity = phase(t, 0.008, 0.093) * (1 - phase(turn, 0.04, 0.32));
        c.globalAlpha = opacity;
        c.lineWidth = 9;
        c.lineCap = 'round';
        for(let i = 0; i < 2; i++){
            const travel = 1 - glide(t, 0.008 + i * 0.018, 0.125 + i * 0.02);
            c.save();
            c.translate(0, i * 19 + travel * 72);
            c.strokeStyle = i === 0 ? '#FFFFFF' : '#A4F5D9';
            c.beginPath();
            c.moveTo(-40, -8);
            c.bezierCurveTo(-10, -8, -7, 27, 38, 4);
            c.stroke();
            c.restore();
        }
        c.fillStyle = '#FFDEAC';
        c.beginPath();
        c.arc(15, -19 - 68 * (1 - sun), 12 * sun, 0, Math.PI * 2);
        c.fill();
        const spread = Math.min(350, Math.min(w, h) * 0.46);
        drawShoreWord(c, (t - 0.038) / 0.326, (w / 2 - x) * 96 / size, spread * 96 / size, opacity);
        c.restore();
    }
    reveal(progress) {
        if (progress <= 0) return;
        const c = this.ctx;
        const w = c.width, h = c.height;
        const band = Math.min(32, h * 0.034);
        const amplitude = Math.min(108, h * 0.135);
        const front = mix(h + amplitude + band * TIDE.length, -amplitude, progress);
        for(let i = 0; i <= TIDE.length; i++){
            const y = front - (TIDE.length - i) * band;
            const a = progress * Math.PI * 2 - i * 0.105;
            c.beginPath();
            c.moveTo(0, y + amplitude * 0.35 * Math.sin(a));
            c.bezierCurveTo(w * 0.32, y - amplitude * (0.78 + 0.2 * Math.sin(a)), w * 0.66, y + amplitude * (0.76 + 0.23 * Math.cos(a)), w, y + amplitude * 0.43 * Math.cos(a));
            c.lineTo(w, h);
            c.lineTo(0, h);
            c.closePath();
            if (i < TIDE.length) {
                c.fillStyle = TIDE[i];
                c.fill();
            } else {
                c.save();
                c.clip();
                c.clearRect(0, 0, w, h);
                c.restore();
            }
        }
    }
    draw(side, edge, t, r, paper, home, top, angle) {
        const c = this.ctx;
        const w = c.width, h = c.height;
        if (w <= 0 || h <= 0) return;
        this.angle = angle;
        const lift = sheetLift(t);
        const horizon = side ? h : mix(h, top + edge, lift);
        const span = side ? mix(w, edge * 1.12, lift) : w;
        if (home) {
            c.fillStyle = '#007B71';
            c.fillRect(0, 0, w, h);
        } else {
            this.sea(span, horizon, t, r);
            this.registerWave(span, horizon, r, side);
        }
        c.save();
        c.translate(0, top);
        this.mark(w, h - top, side, home ? Math.min(LOGO_END, t) : t, r);
        c.restore();
        if (home) return;
        const crest = mix(side ? w : h, side ? edge : top + edge, lift);
        c.fillStyle = paper;
        c.beginPath();
        if (side) {
            c.moveTo(crest, 0);
            c.bezierCurveTo(crest + 52 * lift, h * 0.38, crest - 70 * lift, h * 0.64, crest, h);
            c.lineTo(w, h);
            c.lineTo(w, 0);
        } else {
            const bend = lift * (1 - phase(r, 0.1, 0.94));
            const round = 32 * phase(r, 0.24, 1);
            c.moveTo(0, crest + round);
            c.quadraticCurveTo(0, crest, round, crest);
            c.bezierCurveTo(w * 0.33, crest, w * 0.7, crest - 37 * bend, w - round, crest - 32 * bend);
            c.quadraticCurveTo(w, crest - 32 * bend, w, crest + round - 32 * bend);
            c.lineTo(w, h);
            c.lineTo(0, h);
        }
        c.closePath();
        c.fill();
    }
}
function waves(c, angle) {
    if (c.width <= 0 || c.height <= 0) return;
    c.clearRect(0, 0, c.width, c.height);
    c.save();
    c.scale(c.width / 400, c.height / 160);
    c.strokeStyle = '#42BDA9';
    c.lineWidth = 1;
    for(let i = 0; i < 24; i++){
        const a = angle - i * 0.043;
        const x = 261 + 8 * Math.sin(a);
        const y = 75 + i * 2 + 6 * Math.cos(a);
        const shoulder = 190 - 2 * i + 9 * Math.sin(a + 0.8);
        c.globalAlpha = 0.28 + i * 0.019;
        c.beginPath();
        c.moveTo(-5, 98 + 3 * i + 4 * Math.sin(a + 2.2));
        c.bezierCurveTo(120, 62 + 6 * i + 7 * Math.sin(a + 1.6), 166, shoulder, x, y);
        c.bezierCurveTo(2 * x - 166, 2 * y - shoulder, 385, 10 + i * 5 + 8 * Math.sin(a - 1.4), 430, 38 + i * 5 + 5 * Math.sin(a - 2));
        c.stroke();
    }
    c.restore();
}

return {ShoreArt,phase,glide,launchProgress,sheetLift,LOGO_MS,LOGO_END,waves}
})()
