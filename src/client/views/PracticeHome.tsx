import { useEffect, useMemo, useState } from 'react';
import { Play, Sparkles, CloudDownload, RefreshCw, Plane } from 'lucide-react';
import {
  cardBucket,
  computeTagSummaries,
  practiceReadyCount,
  type CardRecord,
  type PracticeConfig,
  type QueueMode,
} from '../../shared/core.js';
import { formatRelativeTime } from '../components/SyncBadge.js';

export interface PracticeLaunchConfig {
  selectedTags: string[];
  cardCount: number;
  reverseCards: boolean;
  multipleChoice: boolean;
  shuffle: boolean;
  queueMode: QueueMode;
  includeScheduledFallback?: boolean;
}

interface PracticeHomeProps {
  cards: CardRecord[];
  online: boolean;
  syncing: boolean;
  pendingCount: number;
  lastSyncedAt: string | null;
  onSync: () => void;
  onStartSession: (config: PracticeLaunchConfig) => void;
  onSeedStarterDeck: () => Promise<void>;
  onOpenNewCard: () => void;
}

const PREFS_KEY = 'mooncards_practice_prefs_v1';
const MIN_COUNT = 1;
const MAX_COUNT = 100;

function loadPrefs(): Partial<PracticeLaunchConfig> {
  try {
    const parsed: unknown = JSON.parse(localStorage.getItem(PREFS_KEY) || '{}');
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as Partial<PracticeLaunchConfig>;
    }
    return {};
  } catch {
    return {};
  }
}

export function PracticeHome({
  cards,
  online,
  syncing,
  pendingCount,
  lastSyncedAt,
  onSync,
  onStartSession,
  onSeedStarterDeck,
  onOpenNewCard,
}: PracticeHomeProps) {
  const initial = useMemo(() => loadPrefs(), []);
  const [selectedTags, setSelectedTags] = useState<string[]>(
    Array.isArray(initial.selectedTags)
      ? initial.selectedTags.filter((tag): tag is string => typeof tag === 'string')
      : [],
  );
  const [cardCount, setCardCount] = useState<number>(
    typeof initial.cardCount === 'number'
      ? Math.max(MIN_COUNT, Math.min(MAX_COUNT, initial.cardCount))
      : 20,
  );
  const [reverseCards, setReverseCards] = useState<boolean>(Boolean(initial.reverseCards));
  const [multipleChoice, setMultipleChoice] = useState<boolean>(Boolean(initial.multipleChoice));
  const [shuffle, setShuffle] = useState<boolean>(initial.shuffle !== false);
  const [queueMode, setQueueMode] = useState<QueueMode>(
    initial.queueMode === 'due-first' ||
      initial.queueMode === 'new-only' ||
      initial.queueMode === 'mix'
      ? initial.queueMode
      : 'mix',
  );
  const [seeding, setSeeding] = useState(false);

  const allTagStats = useMemo(() => {
    const summaries = computeTagSummaries(cards, Date.now(), false);
    return [...summaries].sort(
      (a, b) =>
        b.due + b.new_count - (a.due + a.new_count) || a.name.localeCompare(b.name),
    );
  }, [cards]);

  // Clean up any selected tag that no longer exists
  useEffect(() => {
    const valid = new Set(allTagStats.map((t) => t.name));
    setSelectedTags((prev) => {
      const next = prev.filter((t) => valid.has(t));
      return next.length === prev.length ? prev : next;
    });
  }, [allTagStats]);

  const choiceAvailable = selectedTags.length === 1;

  useEffect(() => {
    if (!choiceAvailable && multipleChoice) {
      setMultipleChoice(false);
    }
  }, [choiceAvailable, multipleChoice]);

  useEffect(() => {
    try {
      localStorage.setItem(
        PREFS_KEY,
        JSON.stringify({ selectedTags, cardCount, reverseCards, multipleChoice, shuffle, queueMode }),
      );
    } catch {}
  }, [selectedTags, cardCount, reverseCards, multipleChoice, shuffle, queueMode]);

  const config: PracticeConfig = useMemo(
    () => ({
      selected_tags: selectedTags,
      card_count: cardCount,
      reverse_cards: reverseCards,
      multiple_choice: choiceAvailable && multipleChoice,
      shuffle,
      queue_mode: queueMode,
    }),
    [selectedTags, cardCount, reverseCards, choiceAvailable, multipleChoice, shuffle, queueMode],
  );

  const { dueCount, newCount, filteredTotal, runCount } = useMemo(() => {
    const nowMs = Date.now();
    const filtered =
      selectedTags.length === 0
        ? cards
        : cards.filter((c) => c.tags.some((t) => selectedTags.includes(t)));
    let due = 0;
    let fresh = 0;
    for (const c of filtered) {
      const b = cardBucket(c, nowMs);
      if (b === 'due') due++;
      else if (b === 'new') fresh++;
    }
    return {
      dueCount: due,
      newCount: fresh,
      filteredTotal: filtered.length,
      runCount: practiceReadyCount(cards, config, nowMs),
    };
  }, [cards, selectedTags, config]);

  const toggleTag = (name: string) => {
    setSelectedTags((prev) =>
      prev.includes(name) ? prev.filter((t) => t !== name) : [...prev, name],
    );
  };

  if (cards.length === 0) {
    return (
      <div className="px-4 py-10 sm:py-16 w-full max-w-xl mx-auto flex flex-col items-center text-center gap-6">
        <div className="size-14 rounded-2xl bg-green-50 dark:bg-green-950/50 border border-green-200 dark:border-green-900 flex items-center justify-center text-green-600 dark:text-green-400">
          <Sparkles className="size-7" />
        </div>
        <div>
          <h1 className="text-2xl font-bold text-neutral-900 dark:text-neutral-100">
            Your deck is ready
          </h1>
          <p className="mt-2 text-sm text-neutral-600 dark:text-neutral-400 max-w-md">
            Add cards manually, connect an LLM agent via <code className="font-mono">/mcp</code> to
            generate custom decks, or load our Mexican Spanish travel starter pack.
          </p>
        </div>

        <div className="w-full flex flex-col sm:flex-row gap-3">
          <button
            type="button"
            disabled={seeding || !online}
            onClick={async () => {
              setSeeding(true);
              try {
                await onSeedStarterDeck();
              } finally {
                setSeeding(false);
              }
            }}
            className="flex-1 inline-flex items-center justify-center gap-2 px-4 py-3.5 rounded-lg bg-green-600 hover:bg-green-700 text-white font-semibold text-sm transition-colors disabled:opacity-50"
          >
            <Sparkles className="size-4" />
            {seeding ? 'Loading starter cards…' : 'Load Mexican Spanish starter (20 cards)'}
          </button>
          <button
            type="button"
            onClick={onOpenNewCard}
            className="sm:w-auto px-4 py-3.5 rounded-lg border border-neutral-300 dark:border-neutral-700 text-sm font-semibold text-neutral-800 dark:text-neutral-200 hover:bg-neutral-50 dark:hover:bg-neutral-900"
          >
            Create first card
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="px-4 py-6 sm:py-10 w-full max-w-xl mx-auto flex flex-col gap-7 pb-24 sm:pb-12">
      {/* Moon Cards signature hero counter */}
      <div className="text-center flex flex-col items-center gap-1">
        <span className="text-[11px] font-semibold uppercase tracking-[0.18em] text-neutral-500 dark:text-neutral-400">
          Cards in this run
        </span>
        <span className="text-7xl sm:text-8xl font-bold text-neutral-900 dark:text-neutral-100 tabular-nums leading-none">
          {runCount}
        </span>
        <div className="mt-3 flex flex-wrap items-center justify-center gap-x-3 gap-y-1 text-base leading-7 text-neutral-600 dark:text-neutral-400">
          <span>
            <span className="text-neutral-900 dark:text-neutral-100 font-semibold tabular-nums">
              {dueCount}
            </span>{' '}
            due now
          </span>
          <span className="text-neutral-300 dark:text-neutral-700">&middot;</span>
          <span>
            <span className="text-neutral-900 dark:text-neutral-100 font-semibold tabular-nums">
              {newCount}
            </span>{' '}
            new
          </span>
          <span className="text-neutral-300 dark:text-neutral-700">&middot;</span>
          <span>
            <span className="text-neutral-900 dark:text-neutral-100 font-semibold tabular-nums">
              {filteredTotal}
            </span>{' '}
            total
          </span>
        </div>
      </div>

      {/* Primary Launch Controls */}
      <div className="flex flex-col gap-4 pt-6 border-t border-neutral-200 dark:border-neutral-800">
        <button
          type="button"
          disabled={runCount === 0}
          onClick={() =>
            onStartSession({
              selectedTags,
              cardCount,
              reverseCards,
              multipleChoice: choiceAvailable && multipleChoice,
              shuffle,
              queueMode,
            })
          }
          className={`w-full inline-flex items-center justify-center gap-2 px-4 py-4 text-base font-semibold rounded-xl shadow-sm transition-colors ${
            runCount === 0
              ? 'bg-neutral-200 text-neutral-500 cursor-not-allowed dark:bg-neutral-800 dark:text-neutral-500'
              : 'bg-green-600 text-white hover:bg-green-700 active:scale-[0.99] dark:bg-green-700 dark:hover:bg-green-600'
          }`}
        >
          <Play className="size-5 fill-current" />
          {runCount > 0 ? 'Start flashcards' : 'All caught up!'}
        </button>

        {runCount === 0 && filteredTotal > 0 && (
          <button
            type="button"
            onClick={() =>
              onStartSession({
                selectedTags,
                cardCount,
                reverseCards,
                multipleChoice: choiceAvailable && multipleChoice,
                shuffle,
                queueMode,
                includeScheduledFallback: true,
              })
            }
            className="w-full py-2.5 text-sm font-medium rounded-lg border border-neutral-300 dark:border-neutral-700 text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900"
          >
            Practice ahead anyway ({Math.min(cardCount, filteredTotal)} cards)
          </button>
        )}

        {/* Queue Mode selector */}
        <div className="flex items-center justify-between gap-3">
          <span className="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400">
            Card mix
          </span>
          <div className="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 p-0.5 text-xs font-medium">
            {(
              [
                { id: 'mix', label: 'Mix due & new' },
                { id: 'due-first', label: 'Due first' },
                { id: 'new-only', label: 'New only' },
              ] as const
            ).map((opt) => (
              <button
                key={opt.id}
                type="button"
                onClick={() => setQueueMode(opt.id)}
                className={`px-2.5 py-1.5 rounded-md transition-colors ${
                  queueMode === opt.id
                    ? 'bg-white dark:bg-neutral-800 text-neutral-900 dark:text-white shadow-xs'
                    : 'text-neutral-500 dark:text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-200'
                }`}
              >
                {opt.label}
              </button>
            ))}
          </div>
        </div>

        {/* Toggles */}
        <label className="flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 cursor-pointer">
          <input
            type="checkbox"
            checked={shuffle}
            onChange={(e) => setShuffle(e.target.checked)}
            className="mt-0.5 size-4 rounded accent-green-600"
          />
          <span className="min-w-0">
            <span className="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
              Shuffle cards
            </span>
            <span className="block text-xs text-neutral-500 dark:text-neutral-400">
              Randomize card order in each run instead of going in creation order.
            </span>
          </span>
        </label>

        <label className="flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 cursor-pointer">
          <input
            type="checkbox"
            checked={reverseCards}
            onChange={(e) => setReverseCards(e.target.checked)}
            className="mt-0.5 size-4 rounded accent-green-600"
          />
          <span className="min-w-0">
            <span className="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
              Include reverse cards
            </span>
            <span className="block text-xs text-neutral-500 dark:text-neutral-400">
              Every second card shows the answer side first (great for English &rarr; Spanish recall).
            </span>
          </span>
        </label>

        <label
          className={`flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 ${
            choiceAvailable ? 'cursor-pointer' : 'cursor-not-allowed opacity-60'
          }`}
        >
          <input
            type="checkbox"
            checked={choiceAvailable && multipleChoice}
            disabled={!choiceAvailable}
            onChange={(e) => setMultipleChoice(e.target.checked)}
            className="mt-0.5 size-4 rounded accent-green-600 disabled:cursor-not-allowed"
          />
          <span className="min-w-0">
            <span className="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
              Include multiple choice
            </span>
            <span className="block text-xs text-neutral-500 dark:text-neutral-400">
              {choiceAvailable
                ? 'Some cards ask you to pick from four options in this tag.'
                : 'Select exactly one tag below to enable multiple choice.'}
            </span>
          </span>
        </label>

        {/* Card count stepper */}
        <div className="flex items-center justify-between pt-1">
          <label
            htmlFor="card_count_input"
            className="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400"
          >
            Number of cards
          </label>
          <div className="inline-flex items-center bg-white dark:bg-neutral-900 border border-neutral-300 dark:border-neutral-700 rounded-lg overflow-hidden">
            <button
              type="button"
              onClick={() => setCardCount((c) => Math.max(MIN_COUNT, c - 5))}
              disabled={cardCount <= MIN_COUNT}
              className="px-3 py-1.5 text-base text-neutral-700 dark:text-neutral-200 hover:bg-neutral-100 dark:hover:bg-neutral-800 border-r border-neutral-200 dark:border-neutral-800 disabled:opacity-40"
              aria-label="Decrease"
            >
              &minus;
            </button>
            <input
              id="card_count_input"
              type="number"
              min={MIN_COUNT}
              max={MAX_COUNT}
              value={cardCount}
              onChange={(e) => {
                const n = Number(e.target.value);
                if (Number.isFinite(n)) {
                  setCardCount(Math.max(MIN_COUNT, Math.min(MAX_COUNT, Math.round(n))));
                }
              }}
              className="w-14 py-1.5 text-center font-mono text-sm tabular-nums bg-transparent focus:outline-none"
            />
            <button
              type="button"
              onClick={() => setCardCount((c) => Math.min(MAX_COUNT, c + 5))}
              disabled={cardCount >= MAX_COUNT}
              className="px-3 py-1.5 text-base text-neutral-700 dark:text-neutral-200 hover:bg-neutral-100 dark:hover:bg-neutral-800 border-l border-neutral-200 dark:border-neutral-800 disabled:opacity-40"
              aria-label="Increase"
            >
              +
            </button>
          </div>
        </div>

        {/* Tag filter pills */}
        {allTagStats.length > 0 && (
          <div className="pt-1">
            <div className="flex items-center justify-between mb-2">
              <span className="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400">
                Decks / Tags
              </span>
              {selectedTags.length > 0 && (
                <button
                  type="button"
                  onClick={() => setSelectedTags([])}
                  className="text-xs text-neutral-500 hover:text-neutral-900 dark:hover:text-neutral-200"
                >
                  Clear filter
                </button>
              )}
            </div>
            <div className="flex flex-wrap gap-2">
              {allTagStats.map((t) => {
                const active = selectedTags.includes(t.name);
                const ready = t.due + t.new_count;
                return (
                  <button
                    key={t.name}
                    type="button"
                    onClick={() => toggleTag(t.name)}
                    className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-medium border transition-colors ${
                      active
                        ? 'bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900 dark:border-neutral-100'
                        : 'bg-neutral-50 text-neutral-700 border-neutral-200 hover:border-neutral-400 dark:bg-neutral-900 dark:text-neutral-300 dark:border-neutral-800 dark:hover:border-neutral-600'
                    }`}
                  >
                    <span>#{t.name}</span>
                    <span
                      className={`tabular-nums text-[11px] ${
                        active ? 'opacity-80' : 'text-neutral-400 dark:text-neutral-500'
                      }`}
                    >
                      {ready}/{t.total}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>
        )}

        {/* Airplane / Offline readiness strip */}
        <div className="mt-2 rounded-xl border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900/60 px-3.5 py-3 flex items-center justify-between gap-3">
          <div className="flex items-center gap-2.5 min-w-0">
            <Plane className="size-4 text-neutral-500 shrink-0" />
            <div className="min-w-0">
              <div className="text-xs font-semibold text-neutral-800 dark:text-neutral-200 truncate">
                {online
                  ? pendingCount > 0
                    ? `${pendingCount} offline change${pendingCount === 1 ? '' : 's'} waiting to sync`
                    : `Offline ready · ${cards.length} cards downloaded`
                  : `Airplane mode · ${cards.length} cards available locally`}
              </div>
              <div className="text-[11px] text-neutral-500 dark:text-neutral-400">
                Last synced: {formatRelativeTime(lastSyncedAt)}
              </div>
            </div>
          </div>
          <button
            type="button"
            onClick={onSync}
            disabled={!online || syncing}
            className="shrink-0 inline-flex items-center gap-1.5 rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-900 px-2.5 py-1.5 text-xs font-semibold text-neutral-700 dark:text-neutral-200 hover:bg-neutral-100 dark:hover:bg-neutral-800 disabled:opacity-50"
          >
            {syncing ? (
              <RefreshCw className="size-3.5 animate-spin" />
            ) : (
              <CloudDownload className="size-3.5" />
            )}
            {syncing ? 'Syncing' : 'Sync'}
          </button>
        </div>
      </div>
    </div>
  );
}
