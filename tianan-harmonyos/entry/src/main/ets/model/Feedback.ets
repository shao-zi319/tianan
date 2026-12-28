import { BankSummary, PaperScore, Question, StemImage, correct, objective } from './Quiz';

export function isKey(q: Question, index: number): boolean {
  return q.answer.includes(String.fromCharCode(65 + index));
}

// Only a strict subset of valid choices can still become a correct response.
export function resolved(q: Question, picked: number[]): boolean {
  return objective(q) && picked.length > 0 &&
    (correct(picked, q.answer) || picked.some((i: number) => !isKey(q, i)));
}

export function optionState(q: Question, picked: number[], index: number, instant: boolean, study: boolean): string {
  const chosen = picked.includes(index);
  if (study || (instant && resolved(q, picked))) {
    if (isKey(q, index)) return 'right';
    return chosen && !study ? 'wrong' : 'idle';
  }
  return chosen ? (instant ? 'right' : 'selected') : 'idle';
}

export function hasQuestionMarkup(text: string): boolean {
  return /[$*|~<>\x60\\]|\[.*\]|==|_[^_\n]+_|^\s*(?:#|[-+] |\d+[.)] |---)/m.test(text);
}

// Protect complete markup runs before identifying the legacy blank delimiters.
function splitBlanks(stem: string, answer: string): string[] {
  const pieces: string[] = [];
  const token = /\$\$[\s\S]*?\$\$|\$[^\n$]+\$|\\\([\s\S]*?\\\)|\\\[[\s\S]*?\\\]|\x60[^\x60\n]+\x60|__[^_\s][^_\n]*?__|[_＿▁]{2,}|[（(][ \t　]*[)）]|[ \t　]{3,}/g;
  let start = 0;
  let hit = token.exec(stem);
  while (hit) {
    const value = hit[0];
    if (/^[_＿▁]+$/.test(value) || /^[（(]/.test(value) ||
      (value.trim() === '' && hit.index > 0 && stem[hit.index - 1] !== '\n')) {
      pieces.push(stem.slice(start, hit.index));
      start = hit.index + value.length;
    }
    hit = token.exec(stem);
  }
  // Legacy "__和__" denotes two blanks when the answer supplies two keys.
  if (!pieces.length && /__/.test(stem) && /[;；、\n]/.test(answer)) {
    const legacy = stem.split(/_{2,}/);
    if (legacy.length === 3) return legacy;
  }
  pieces.push(stem.slice(start));
  return pieces;
}

// Odd positions are blank keys. Keep the slots even if the answer is unavailable.
export function fillParts(q: Question): string[] {
  if (q.type !== 'fill') return [];
  const answer = (q.reference || '').trim();
  let pieces = splitBlanks(q.stem, answer);
  if (pieces.length === 1) {
    // Some imported stems lost their leading blank when whitespace was stripped.
    pieces = /^(是|常用于)/.test(q.stem) ? ['', q.stem] : [q.stem, ''];
  }
  const count = pieces.length - 1;
  let keys = [answer];
  if (count > 1) {
    keys = answer.split(/\s*(?:;(?!\s*["'])|[；、\n])\s*/);
    if (keys.length === 1) keys = answer.split(/\s+/);
  }
  const parts: string[] = [pieces[0]];
  for (let i = 0; i < count; i++) {
    parts.push(keys.length === count ? keys[i].trim() : '');
    parts.push(pieces[i + 1]);
  }
  return parts;
}

export function richFill(q: Question): boolean {
  return q.type === 'fill' && (!!q.stemImages?.length || fillParts(q).some((part: string) => hasQuestionMarkup(part)));
}

// Never send the answer keys to the Web view while a learner is answering.
export function displayStem(q: Question): string {
  if (q.type !== 'fill') return q.stem;
  if (!richFill(q)) return q.stem.replace(/_{2,}/g, '＿＿＿');
  return fillParts(q).map((part: string, i: number) =>
    i % 2 === 0 ? part : '【第' + ((i + 1) / 2) + '空】').join('');
}

export interface StemBlock { text: string; asset?: StemImage; }
export function stemBlocks(q: Question): StemBlock[] {
  const images = q.stemImages || [];
  const parts = displayStem(q).split(/\{\{img:([1-6])\}\}/);
  const result: StemBlock[] = [];
  const used: number[] = [];
  parts.forEach((s: string, i: number) => {
    if (i % 2 === 0) {
      if (s.trim()) result.push({text: s});
    } else {
      const index = Number(s) - 1;
      used.push(index);
      result.push({text: '图 ' + s, asset: images[index]});
    }
  });
  images.forEach((a: StemImage, i: number) => {
    if (!used.includes(i)) result.push({text: '图 ' + (i + 1), asset: a});
  });
  return result;
}

export interface StemToken {
  slot: number;
  text: string;
  suffix: string;
}

// Keep a closing mark with the preceding word or field, even at a line break.
export function stemTokens(parts: string[]): StemToken[] {
  const tokens: StemToken[] = [];
  parts.forEach((part: string, i: number) => {
    if (i % 2 === 1) {
      tokens.push({ slot: (i - 1) / 2, text: part, suffix: '' });
      return;
    }
    const words = part.trim().match(/[（(“「《]*([a-zA-Z0-9]+(?:[.\-][a-zA-Z0-9]+)*|.)/gu) || [];
    for (let word of words) {
      const prev = tokens[tokens.length - 1];
      if (prev && /^[，。！？、；：”」》）),.!?;:]+$/.test(word)) {
        prev.suffix += word;
      } else {
        tokens.push({ slot: -1, text: word, suffix: '' });
      }
    }
  });
  return tokens;
}

export function fillState(value: string, key: string, checked: boolean): string {
  if (!value.trim()) return 'idle';
  if (!checked || !key.trim()) return 'selected';
  if (value.trim() === key.trim()) return 'right';
  // Only strip presentation from the authored key. Keep the student's input literal.
  const plain = key.trim().replace(/<\/?(?:mark|u|sub|sup)>|<(?:font\s+color|span\s+style)=[^>]+>|<\/(?:font|span)>/gi, '')
    .replace(/(\*\*|__|==|~~|\x60)(.+?)\1/g, '$2')
    .replace(/^(\*|_)(.+)\1$/, '$2')
    .replace(/\$\$([\s\S]+?)\$\$|\$([^$\n]+)\$|\\\((.+?)\\\)|\\\[([\s\S]+?)\\\]/g, '$1$2$3$4');
  return value.trim() === plain.trim() ? 'right' : 'wrong';
}

export function fillSummary(values: string[]): string {
  if (!values.some((v: string) => !!v.trim())) return '';
  return values.map((v: string) => v.trim() || '（未填）').join('、');
}

// Pending answers share the visited color until the question has a verdict.
export function progressState(q: Question, seen: boolean, picked: number[], blanks: string[],
  checked: boolean, verdict: string): string {
  if (!seen) return 'idle';
  if (resolved(q, picked)) return correct(picked, q.answer) ? 'right' : 'wrong';
  if (q.type === 'fill' && checked && q.answerSource !== 'student_reference') {
    const parts = fillParts(q);
    const states = blanks.map((value: string, i: number) => fillState(value, parts[2 * i + 1], true));
    if (states.includes('wrong')) return 'wrong';
    if (states.length && states.every((state: string) => state === 'right')) return 'right';
  }
  if (q.type === 'short') {
    if (verdict === '正确') return 'right';
    if (verdict === '错误') return 'wrong';
  }
  return 'seen';
}

export function progressIndex(x: number, width: number, count: number): number {
  if (width <= 0 || count <= 0) return -1;
  return Math.max(0, Math.min(count - 1, Math.floor(x * count / width)));
}

// Freeze the verdict at submission. Later review requests are for feedback only.
export function submissionState(q: Question, picked: number[], written: string, verdict: string, blanks: string[],
  hasInk: boolean = false): string {
  if (objective(q)) return correct(picked, q.answer) ? 'right' : 'wrong';
  if (q.type === 'fill') {
    const keys = fillParts(q).filter((part: string, i: number) => i % 2 === 1);
    if (q.answerSource === 'student_reference' || !keys.length || keys.some((key: string) => !key.trim())) return 'self';
    return blanks.length === keys.length && keys.every((key: string, i: number) =>
      fillState(blanks[i], key, true) === 'right') ? 'right' : 'wrong';
  }
  if (q.type === 'short') {
    if ((!written.trim() && !hasInk) || verdict === '错误') return 'wrong';
    if (verdict === '正确') return 'right';
    if (verdict === '部分正确') return 'partial';
    return 'fallback';
  }
  return 'self';
}

export function credit(state: string): number {
  return state === 'right' ? 1 : state === 'partial' || state === 'fallback' ? 0.5 : 0;
}

export function pointsLabel(hits: number, graded: number): string {
  return graded ? Math.round(hits * 1000 / graded) / 10 + ' 分' : '待自评';
}

export function scoreLabel(hits: number, total: number, graded: number): string {
  return pointsLabel(hits, graded) + ' · 答对 ' + hits + ' / ' + total + ' 题' +
    (graded < total ? ' · ' + (total - graded) + ' 题待自评' : '');
}

// Keep one summary per real paper even after the detailed history rolls past 50 entries.
export function latestScores(rows: PaperScore[], older: PaperScore[] = []): PaperScore[] {
  const seen = new Set<string>();
  const result: PaperScore[] = [];
  rows.concat(older).forEach((r: PaperScore) => {
    if (!r || !r.bankCode || !r.bankId || seen.has(r.bankId)) return;
    seen.add(r.bankId);
    result.push({bankId: r.bankId, bankCode: r.bankCode, version: r.version,
      correct: r.correct, total: r.total, graded: r.graded});
  });
  return result;
}

export function previousScore(rows: PaperScore[], bank?: BankSummary): string {
  if (!bank || !bank.canPractice) return '';
  const r = rows.find((row: PaperScore) => row.bankId === bank.id && row.bankCode === bank.code);
  if (!r || (r.version && r.version !== bank.version)) return '';
  if (r.graded === undefined) {
    // Legacy attempts only stored the objective-question denominator.
    return r.total ? '上次客观题 ' + scoreLabel(r.correct, r.total, r.total) : '上次为自评练习';
  }
  return '上次 ' + scoreLabel(r.correct, r.total, r.graded);
}
