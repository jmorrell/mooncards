import { useEffect } from 'react';
import { CheckCircle2 } from 'lucide-react';
import type { SessionStatsResult } from './PracticeSession.js';

interface SessionCompleteProps {
  stats: SessionStatsResult;
  onDone: () => void;
}

function formatDuration(ms: number): string {
  const secs = Math.max(1, Math.round(ms / 1000));
  if (secs < 60) return `${secs}s`;
  const mins = Math.floor(secs / 60);
  const rem = secs % 60;
  return `${mins}m ${rem}s`;
}

export function SessionComplete({ stats, onDone }: SessionCompleteProps) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Enter' || e.key === 'Escape') {
        e.preventDefault();
        onDone();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onDone]);

  return (
    <div className="px-4 py-12 flex items-center justify-center">
      <div className="w-full max-w-md rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-7 text-center shadow-sm">
        <CheckCircle2 className="size-14 text-green-500 mx-auto mb-3" />
        <h2 className="text-2xl font-bold text-neutral-900 dark:text-neutral-100">Well Done!</h2>
        <p className="mt-1 text-sm text-neutral-500 dark:text-neutral-400 mb-6">
          Session saved locally and queued for sync.
        </p>

        <div className="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-4 mb-6">
          <div className="grid grid-cols-2 gap-4 pb-4 border-b border-neutral-200 dark:border-neutral-700">
            <div>
              <div className="text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
                Time spent
              </div>
              <div className="text-2xl font-bold tabular-nums mt-1">
                {formatDuration(stats.durationMs)}
              </div>
            </div>
            <div>
              <div className="text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
                Cards
              </div>
              <div className="text-2xl font-bold tabular-nums mt-1">{stats.totalCards}</div>
            </div>
          </div>

          <div className="grid grid-cols-4 gap-2 pt-3">
            <div>
              <div className="text-lg font-bold text-red-500 tabular-nums">{stats.ratings.Again}</div>
              <div className="text-[11px] text-neutral-500 dark:text-neutral-400">Again</div>
            </div>
            <div>
              <div className="text-lg font-bold text-orange-500 tabular-nums">{stats.ratings.Hard}</div>
              <div className="text-[11px] text-neutral-500 dark:text-neutral-400">Hard</div>
            </div>
            <div>
              <div className="text-lg font-bold text-amber-500 tabular-nums">{stats.ratings.Good}</div>
              <div className="text-[11px] text-neutral-500 dark:text-neutral-400">Good</div>
            </div>
            <div>
              <div className="text-lg font-bold text-green-600 dark:text-green-400 tabular-nums">
                {stats.ratings.Easy}
              </div>
              <div className="text-[11px] text-neutral-500 dark:text-neutral-400">Easy</div>
            </div>
          </div>
        </div>

        <button
          type="button"
          onClick={onDone}
          className="w-full py-3 rounded-xl bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 text-sm font-semibold hover:opacity-90"
        >
          Back to practice
        </button>
      </div>
    </div>
  );
}
