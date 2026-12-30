import { Edition } from './Types';
import { Question } from '../model/Quiz';
import { normalized } from './Common';

const MIN_LENGTH = 12;
const MAX_LENGTH = 256;

function clean(stem: string): string {
  const text = normalized(stem).replace(/[\s，。、；：？！…“”‘’【】]+/g, '');
  return text.length > MAX_LENGTH ? text.slice(0, 128) + text.slice(-128) : text;
}

function grams(value: string): Set<string> {
  const result = new Set<string>();
  for (let i = 0; i + 2 <= value.length; i++) result.add(value.slice(i, i + 2));
  return result;
}

function dice(left: Set<string>, right: Set<string>): number {
  let count = 0;
  right.forEach((key: string) => { if (left.has(key)) count++; });
  return left.size + right.size ? 2 * count / (left.size + right.size) : 0;
}

// AI variants can intentionally change quantities. Only display a comparison, never reject or merge on similarity.
export function similarExercise(target: Edition, pool: Edition[], excluded: string[]): Edition | undefined {
  const text = clean(target.stem);
  if (text.length < MIN_LENGTH) return undefined;
  const tokens = grams(text);
  const pattern = text.replace(/[0-9０-９]+/g, '#');
  const compareNumbers = pattern !== text && pattern.replace(/#/g, '').length >= 8;
  const ignored = new Set<string>(excluded);
  let best: Edition | undefined = undefined;
  let score = 0;
  for (const other of pool) {
    if (other.id === target.id || ignored.has(other.key)) continue;
    const value = clean(other.stem);
    if (value.length < MIN_LENGTH) continue;
    const numbersMatch = compareNumbers && pattern === value.replace(/[0-9０-９]+/g, '#');
    if (!numbersMatch && Math.abs(text.length - value.length) > text.length / 4) continue;
    const similarity = value === text ? 1 : numbersMatch ? 0.99 : dice(tokens, grams(value));
    if (similarity < 0.84 || similarity < score || (similarity === score && (!other.verified || best?.verified))) continue;
    best = other;
    score = similarity;
    if (score === 1 && other.verified) break;
  }
  return best;
}

// A bounded local screening pass. Exact conflicts remain the responsibility of checkImport.
// Sample anchors from prior stems to limit the posting list, then verify with a bigram Dice score.
export function similarStems(prior: Question[], incoming: Question[], skipped: number[]): number[] {
  const known = new Map<string, string[]>();
  const omitted = new Set<number>(skipped);
  const alerts: number[] = [];
  const add = (text: string): void => {
    if (text.length < MIN_LENGTH) return;
    const stride = Math.max(1, Math.floor(text.length / 10));
    for (let i = 0; i + 3 <= text.length; i += stride) {
      const key = text.slice(i, i + 3);
      const list = known.get(key) || [];
      if (list.length < 12 && !list.includes(text)) list.push(text);
      known.set(key, list);
    }
  };
  for (const q of prior) add(clean(q.stem));
  incoming.forEach((q: Question, index: number) => {
    if (omitted.has(index + 1)) return;
    const text = clean(q.stem);
    if (text.length < MIN_LENGTH) return;
    const tokens = grams(text);
    const visited = new Set<string>();
    let found = false;
    for (let i = 0; !found && i + 3 <= text.length && visited.size < 48; i++) {
      const candidates = known.get(text.slice(i, i + 3)) || [];
      for (const other of candidates) {
        if (visited.has(other) || Math.abs(text.length - other.length) > text.length / 4) continue;
        visited.add(other);
        if (dice(tokens, grams(other)) >= 0.84) {
          found = true;
          break;
        }
      }
    }
    if (found) alerts.push(index + 1);
    add(text);
  });
  return alerts;
}
