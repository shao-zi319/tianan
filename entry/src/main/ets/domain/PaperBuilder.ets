import { Edition, Job, Batch, TYPES, DIFFICULTY } from './Types';
import { Coverage } from './Bank';
import { Target, writingJob } from './Jobs';
import { requireThat } from './Common';

// Allocate requested per-cell minima first. Every batch still passes the original writer's size,
// type, level and aggregate count checks, and carries the exact remaining types through retries.
export function targetedJob(name: string, targets: Target[], types: string[], level: number,
  size: number, gaps: Coverage[]): Job {
  const job = writingJob(name, targets, types, level, size);
  if (!gaps.length) return job;
  const batches: Batch[] = [];
  for (const target of targets) {
    const row = gaps.find((c: Coverage) => c.topic.id === target.topic);
    requireThat(!!row && !row.topic.skipped && row.gap >= target.count, '知识点缺口已变化，请重新核对。');
    let remaining = target.count;
    if (row && row.topic.minima) {
      row.topic.minima.forEach((minimum: number, i: number) => {
        const count = Math.min(remaining, minimum - row.cells[i]);
        if (count <= 0) return;
        const cell: Target = { topic: target.topic, count: count, citation: target.citation };
        const kind = TYPES[Math.floor(i / DIFFICULTY.length)];
        const piece = writingJob(name, [cell], [kind], 1 + i % DIFFICULTY.length, size);
        piece.batches.forEach((b: Batch) => batches.push(b));
        remaining -= count;
      });
    }
    if (remaining) {
      const rest: Target = { topic: target.topic, count: remaining, citation: target.citation };
      writingJob(name, [rest], types, level, size).batches.forEach((b: Batch) => batches.push(b));
    }
  }
  job.batches = batches;
  return job;
}

// Keep the ranked candidates stable, but reserve enough slots for distinct user-requested types.
// A manual sheet and a whole paper are never silently reordered.
export function pickSheet(candidates: Edition[], count: number, kinds: string[]): Edition[] {
  if (!Number.isInteger(count) || count <= 0) return [];
  if (kinds.length < 2 || count >= candidates.length) return candidates.slice(0, count);
  const missing = new Set<string>(kinds);
  const take = new Set<string>();
  for (const q of candidates) {
    if (missing.delete(q.type)) take.add(q.key);
    if (!missing.size || take.size >= count) break;
  }
  for (const q of candidates) {
    if (take.size >= count) break;
    take.add(q.key);
  }
  return candidates.filter((q: Edition) => take.has(q.key));
}
