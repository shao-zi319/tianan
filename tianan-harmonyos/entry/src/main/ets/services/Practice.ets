import { BankSummary } from '../model/Quiz';
import { post } from './Gateway';

interface PracticeStart {
  id: string;
  code: string;
  version: string;
  at: number;
}

export interface RecentPractice {
  bank: string;
  course: string;
  title: string;
  at: number;
}

export function practiceTime(at: number): string {
  const date = new Date(at);
  return date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' +
    String(date.getDate()).padStart(2, '0') + ' ' + String(date.getHours()).padStart(2, '0') + ':' +
    String(date.getMinutes()).padStart(2, '0');
}

// Callers capture the account and program's storage key before any network request.
export async function syncPractice(token: string, major: string, read: () => string,
  write: (value: string) => void, bank?: BankSummary): Promise<void> {
  let items: PracticeStart[] = [];
  try {
    const saved = JSON.parse(read() || '[]') as PracticeStart[];
    if (Array.isArray(saved)) {
      saved.slice(0, 5).forEach((s: PracticeStart) => {
        if (s && typeof s.id === 'string' && typeof s.code === 'string' && typeof s.version === 'string' &&
          Number.isSafeInteger(s.at) && s.at > 0 && s.id !== bank?.id) {
          items.push({id: s.id, code: s.code, version: s.version, at: s.at});
        }
      });
    }
  } catch (_) {}
  if (bank && bank.code) {
    items.unshift({id: bank.id, code: bank.code, version: bank.version, at: Date.now()});
    items = items.slice(0, 5);
  }
  if (!items.length) return;
  const snapshot = JSON.stringify(items);
  if (bank) {
    try { write(snapshot); } catch (_) {}
  }
  try {
    await post<Object>('banks/practice', token, JSON.stringify({major: major, items: items}));
    // A slower response must not discard a newer start, including another try at the same paper.
    if (read() === snapshot) write('[]');
  } catch (_) {
    // Offline or older server. Retry on the next catalog refresh or practice.
  }
}
