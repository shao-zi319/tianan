import { inlineNumbers, hasQuestionMarkup } from './Feedback';

export interface InlineRun { text: string; bold: boolean; }
export interface TableRow { cells: string[]; header: boolean; }
export interface InlineBlock { runs: InlineRun[]; rows: TableRow[]; alignment: string[]; }

function cells(value: string): string[] {
  const text = value.trim();
  if (!text.startsWith('|') || !text.endsWith('|')) return [];
  return text.slice(1, -1).split('|').map((v: string) => v.trim());
}

// Render the common quiz subset in native text. Unsupported Markdown or math falls through intact to the offline renderer.
export function inlineBlock(value: string): InlineBlock | undefined {
  let text = inlineNumbers(value);
  const result: InlineBlock = {runs: [], rows: [], alignment: []};
  if (!hasQuestionMarkup(text)) {
    result.runs.push({text: text, bold: false});
    return result;
  }
  if (text.includes('|')) {
    const lines = text.trim().split(/\r?\n/);
    const first = lines.findIndex((s: string) => s.trim().startsWith('|'));
    if (first < 0 || lines.length - first < 3 || lines.length - first > 16) return undefined;
    const align = cells(lines[first + 1]);
    if (align.length < 2 || align.length > 4 || !align.every((v: string) => /^:?-{3,}:?$/.test(v))) return undefined;
    result.alignment = align.map((v: string) => v.endsWith(':') ? v.startsWith(':') ? 'center' : 'end' : 'start');
    for (let i = first; i < lines.length; i++) {
      if (i === first + 1) continue;
      const row = cells(lines[i]);
      if (row.length !== align.length || row.some((v: string) => v.length > 32 || hasQuestionMarkup(v))) return undefined;
      result.rows.push({cells: row, header: i === first});
    }
    text = lines.slice(0, first).join('\n').trim();
  }
  const chunks = text.split('**');
  if (chunks.length % 2 === 0 || chunks.length > 33 || chunks.some((v: string) => hasQuestionMarkup(v))) return undefined;
  chunks.forEach((part: string, i: number) => {
    if (part) result.runs.push({text: part, bold: i % 2 === 1});
  });
  return result;
}
