import { SHAPES, Tool } from './InkDrawing';

export function isBrush(tool: Tool): boolean {
  return tool === Tool.Pen || tool === Tool.Pencil || tool === Tool.Highlight;
}

export function maxInkWidth(tool: Tool): number {
  if (tool === Tool.Text || tool === Tool.Eraser) return 64;
  return tool === Tool.Highlight ? 40 : 12;
}

export function minInkWidth(tool: Tool): number {
  return tool === Tool.Text ? 12 : maxInkWidth(tool) > 12 ? 5 : 0.5;
}

export const NIB_NAMES: string[] = ['圆珠笔', '钢笔', '秀丽笔', '毛笔'];
export const ERASERS: string[] = ['点擦除', '笔划擦除', '圈选擦除'];
export const TARGETS: string[] = ['图像', '文本框', '手写', '附件'];

export class InkCommands {
  choose: (tool: Tool) => void = () => {};
  sample: (slot?: number) => void = () => {};
}

export class FavoritePen {
  tool: Tool = Tool.Pen;
  nib: number = 0;
  width: number = 2.2;
  color: string = '';
  opacity: number = 1;
}

function validColor(value: string): boolean {
  return typeof value === 'string' && (value === '' || /^#[0-9a-fA-F]{6}$/.test(value));
}

// Tool slots match InkDrawing. A temporary tool must never replace the last writing brush.
export class InkPreferences {
  brush: Tool = Tool.Pen;
  widths: number[] = [0, 0, 2.2, 1.4, 16, 20, 1.5, 22, 2.2, 0, 42, 0, 3];
  colors: string[] = ['', '', '', '', '#F4CC38', '', '#19AF99', '', '', '', '', '', '#FF252D'];
  shape: string = '直线';
  manualShape: string = '直线';
  pauseShape: boolean = true;
  assist: boolean = true;
  anchorLock: boolean = true;
  snaps: boolean[] = [true, true, true, true, true];
  guides: boolean = false;

  nib: number = 0;
  opacity: number[] = [1, 1, 1, 0.68, 0.43, 1, 1, 1, 1];
  favorites: FavoritePen[] = [];
  showFavorites: boolean = true;
  // Three slots per tool. The pen nibs share the same ink settings as on the wheel.
  quickWidths: number[] = [1, 2.2, 5, 0.7, 1.4, 3, 9, 16, 28, 1, 2.2, 5];
  quickColors: string[] = ['#D77E7E', '#EF3929', '', '#D77E7E', '#EF3929', '',
    '#F4CC38', '#83DE82', '#F090AF', '#D77E7E', '#EF3929', ''];
  recent?: string[];
  eraserMode: number = 1;
  highlightsOnly: boolean = false;
  laserPoint: boolean = false;
  pressureEraser: boolean = true;
  sensitivity: number = 75;
  wholeLoop: boolean = true;
  autoReturn: boolean = false;
  rectangle: boolean = false;
  targets: boolean[] = [true, true, true, true];
  fingers: boolean = false;

  slot(tool: Tool, index: number): number {
    return (tool === Tool.Pencil ? 3 : tool === Tool.Highlight ? 6 : tool === Tool.Shape ? 9 : 0) + index;
  }

  updatePreset(tool: Tool, index: number, value: number): void {
    const slots = this.quickWidths.slice();
    slots[this.slot(tool, index)] = value;
    this.quickWidths = slots;
    this.setWidth(tool, value);
  }

  setWidth(tool: Tool, value: number): void {
    const widths = this.widths.slice();
    widths[tool] = value;
    this.widths = widths;
  }

  setColor(tool: Tool, value: string, index: number = -1): void {
    const colors = this.colors.slice();
    colors[tool] = value;
    this.colors = colors;
    if (isBrush(tool) || tool === Tool.Shape) {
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

  setOpacity(tool: Tool, value: number): void {
    const alpha = this.opacity.slice();
    alpha[tool] = value;
    this.opacity = alpha;
  }

  favoriteIndex(tool: Tool): number {
    return this.favorites.findIndex((f: FavoritePen) => f.tool === tool &&
      (tool !== Tool.Pen || f.nib === this.nib) && f.width === this.widths[tool] &&
      f.color === this.colors[tool] && f.opacity === this.opacity[tool]);
  }

  toggleFavorite(tool: Tool): void {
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

  static restore(raw: string): InkPreferences {
    const prefs = new InkPreferences();
    if (!raw) return prefs;
    try {
      const saved = JSON.parse(raw) as InkPreferences;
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
        prefs.targets = TARGETS.map((label: string, i: number) =>
          saved.targets[i === 3 && saved.targets.length === 5 ? 4 : i] !== false);
      }
      if (Array.isArray(saved.quickColors) && saved.quickColors.length === prefs.quickColors.length &&
        saved.quickColors.every(validColor)) {
        prefs.quickColors = saved.quickColors;
      } else if (Array.isArray(saved.recent) && saved.recent.length === 2 && saved.recent.every(validColor)) {
        const currentPenColor = prefs.colors[Tool.Pen];
        let position = 0;
        for (const old of saved.recent) {
          if (old) {
            prefs.setColor(Tool.Pen, old, position);
            position++;
          }
        }
        prefs.colors[Tool.Pen] = currentPenColor;
      }
      if (Array.isArray(saved.quickWidths)) {
        for (const t of [Tool.Pen, Tool.Pencil, Tool.Highlight, Tool.Shape]) {
          for (let i = 0; i < 3; i++) {
            const j = prefs.slot(t, i), v = saved.quickWidths[j];
            if (Number.isFinite(v) && v >= minInkWidth(t) && v <= maxInkWidth(t)) prefs.quickWidths[j] = v;
          }
        }
      }
      if (Array.isArray(saved.favorites)) {
        prefs.favorites = saved.favorites.filter((f: FavoritePen) => !!f && isBrush(f.tool) && !!NIB_NAMES[f.nib] &&
          validColor(f.color) && Number.isFinite(f.width) && f.width >= minInkWidth(f.tool) &&
          f.width <= maxInkWidth(f.tool) && Number.isFinite(f.opacity) && f.opacity > 0 && f.opacity <= 1);
      }
      if (isBrush(saved.brush)) prefs.brush = saved.brush;
      if (SHAPES.includes(saved.shape)) prefs.shape = saved.shape;
      if (SHAPES.indexOf(saved.manualShape) > 0) prefs.manualShape = saved.manualShape;
      else if (prefs.shape !== '智能') prefs.manualShape = prefs.shape;
      prefs.pauseShape = saved.pauseShape !== false;
      prefs.assist = saved.assist !== false;
      prefs.anchorLock = saved.anchorLock !== false;
      if (Array.isArray(saved.snaps)) prefs.snaps = prefs.snaps.map((allowed: boolean, i: number) => saved.snaps[i] !== false);
      const tools: Tool[] = [Tool.Pen, Tool.Pencil, Tool.Highlight, Tool.Eraser, Tool.Text, Tool.Shape,
        Tool.Laser];
      for (const tool of tools) {
        if ((isBrush(tool) || tool === Tool.Shape) && Array.isArray(saved.opacity)) {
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
          // Empty means automatic ink that adapts to the current theme.
          if (validColor(color)) {
            prefs.setColor(tool, tool === Tool.Laser && color === '#ED394C' ? '#FF252D' : color);
          }
        }
      }
    } catch (_) {
      // A damaged local preference file should not block handwriting.
    }
    return prefs;
  }
}
