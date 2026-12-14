import {
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type TouchEvent as ReactTouchEvent,
} from 'react';
import { ArrowLeft, Check, Copy, Flag, Pencil } from 'lucide-react';
import {
  choiceBuildOptions,
  fsrsPreviewIntervals,
  practiceAdvanceSession,
  type CardRecord,
  type CardStyle,
  type ChoiceOption,
  type RatingName,
  type ReviewMode,
  type SessionItem,
  type StudySession,
} from '../../shared/core.js';
import { AskCardButton } from '../components/CardChatSheet.js';
import { CardContent } from '../components/CardContent.js';
import { CardEditModal, type CardFields } from '../components/CardEditModal.js';
import { copyCardToClipboard } from '../lib/clipboard.js';

export interface SessionStatsResult {
  totalCards: number;
  durationMs: number;
  ratings: Record<RatingName, number>;
}

interface PracticeSessionProps {
  initialSession: StudySession;
  poolCards: CardRecord[];
  chatOpen: boolean;
  onAskCard: (card: CardRecord) => void;
  deckName: string;
  cardStyle: CardStyle;
  allTags: string[];
  onRateCard: (card: CardRecord, rating: RatingName, mode: ReviewMode) => Promise<CardRecord>;
  onUpdateCard: (card: CardRecord, patch: Partial<CardFields>) => Promise<CardRecord>;
  onDeleteCard: (uuid: string) => Promise<void>;
  onComplete: (stats: SessionStatsResult) => void;
  onExit: () => void;
}

type ExitPhase = 'done-out' | 'done-fade' | 'req-out' | 'req-under';

const P = {
  visible: 3,
  peekY: 16,
  peekScale: 0.045,
  peekOpacity: 0.12,
  exitOutMs: 170,
  exitHoldMs: 90,
  exitFadeMs: 260,
  reqOutMs: 170,
  reqHoldMs: 90,
  reqUnderMs: 300,
  reqX: -26,
  reqY: 92,
  reqScale: 0.82,
  reqRot: -4,
};

function itemKey(item: SessionItem): string {
  return `${item.card_uuid}:${item.reversed ? 'r' : 'f'}:${item.choice ? 'c' : 'n'}`;
}

export function PracticeSession({
  initialSession,
  poolCards,
  chatOpen,
  onAskCard,
  deckName,
  cardStyle,
  allTags,
  onRateCard,
  onUpdateCard,
  onDeleteCard,
  onComplete,
  onExit,
}: PracticeSessionProps) {
  const startedAtRef = useRef(Date.now());
  const completedRef = useRef(false);
  const advanceLockRef = useRef(false);
  const timersRef = useRef<Array<ReturnType<typeof setTimeout>>>([]);
  const choiceSeedsRef = useRef(new Map<string, number>());

  const [session, setSession] = useState<StudySession>(initialSession);
  const [showBack, setShowBack] = useState(false);
  const [picked, setPicked] = useState<number | null>(null);
  const [exitPhase, setExitPhase] = useState<ExitPhase | null>(null);
  const [reqInfo, setReqInfo] = useState<{ depth: number; reqCase: 1 | 2 | 3 } | null>(null);
  // Keep a stable edit form while background sync refreshes the queue.
  const [editing, setEditing] = useState<CardRecord | null>(null);
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  // Touch swipe tracking (only active when back is shown on non-choice cards)
  const dragStartRef = useRef<{ x: number; y: number; axis: null | 'x' | 'y' } | null>(null);
  const [dragX, setDragX] = useState(0);
  const [dragging, setDragging] = useState(false);

  const cardByUuid = useMemo(
    () => new Map(poolCards.map((card) => [card.uuid, card])),
    [poolCards],
  );

  const currentItem = session.items[0] ?? null;
  const currentCard = currentItem ? cardByUuid.get(currentItem.card_uuid) ?? null : null;

  const currentOptions = useMemo<ChoiceOption[] | null>(() => {
    if (!currentItem || !currentCard || !currentItem.choice) return null;
    const key = itemKey(currentItem);
    let seed = choiceSeedsRef.current.get(key);
    if (seed === undefined) {
      seed = Math.floor(Math.random() * 2_000_000_000) + 1;
      choiceSeedsRef.current.set(key, seed);
    }
    return choiceBuildOptions(currentCard, poolCards, currentItem.reversed, seed);
  }, [currentItem, currentCard, poolCards]);

  const hasChoice = currentOptions !== null && currentOptions.length > 0;

  const intervals = useMemo(() => {
    if (!currentCard) return null;
    return fsrsPreviewIntervals(currentCard, Date.now());
  }, [currentCard]);

  const displayItems = useMemo(() => {
    const items = session.items.slice(0, P.visible + 1);
    let depth = 0;
    return items.map((item, index) => {
      const exiting = index === 0 && exitPhase ? exitPhase : null;
      const itemDepth = depth;
      if (!exiting) depth += 1;
      return {
        item,
        index,
        depth: itemDepth,
        exiting,
        card: cardByUuid.get(item.card_uuid) ?? null,
      };
    });
  }, [session.items, exitPhase, cardByUuid]);

  const schedule = useCallback((ms: number, fn: () => void) => {
    const timer = setTimeout(() => {
      timersRef.current = timersRef.current.filter((t) => t !== timer);
      fn();
    }, ms);
    timersRef.current.push(timer);
  }, []);

  useEffect(
    () => () => {
      for (const timer of timersRef.current) clearTimeout(timer);
      timersRef.current = [];
    },
    [],
  );

  const statsFromSession = useCallback(
    (s: StudySession): SessionStatsResult => ({
      totalCards: s.hard_count + s.good_count + s.easy_count,
      durationMs: Date.now() - startedAtRef.current,
      ratings: {
        Again: s.again_count,
        Hard: s.hard_count,
        Good: s.good_count,
        Easy: s.easy_count,
      },
    }),
    [],
  );

  useEffect(() => {
    if (session.finished && !completedRef.current) {
      completedRef.current = true;
      onComplete(statsFromSession(session));
    }
  }, [session, onComplete, statsFromSession]);

  // If the current card was deleted while studying, skip it safely.
  useEffect(() => {
    if (exitPhase || session.items.length === 0 || currentCard) return;
    const remaining = session.items.slice(1);
    setSession({
      ...session,
      items: remaining,
      finished: remaining.length === 0,
    });
    setShowBack(false);
    setPicked(null);
  }, [exitPhase, session, currentCard]);

  const submitRating = useCallback(
    (rating: RatingName) => {
      if (!currentItem || !currentCard || exitPhase || advanceLockRef.current) return;
      advanceLockRef.current = true;
      const mode: ReviewMode = hasChoice ? 'choice' : 'flashcard';
      const nextSession = practiceAdvanceSession(session, rating);
      const ahead = Math.max(0, session.items.length - 1);

      setShowBack(false);
      setDragX(0);
      setDragging(false);

      // Persist rating offline-first immediately
      onRateCard(currentCard, rating, mode).catch(() => {});

      const finishAdvance = () => {
        setSession(nextSession);
        setExitPhase(null);
        setReqInfo(null);
        setPicked(null);
        advanceLockRef.current = false;
      };

      if (rating === 'Again') {
        const reqCase: 1 | 2 | 3 = ahead === 0 ? 2 : ahead <= P.visible ? 3 : 1;
        setReqInfo({ depth: ahead, reqCase });
        setExitPhase('req-out');
        schedule(P.reqOutMs + P.reqHoldMs, () => setExitPhase('req-under'));
        schedule(P.reqOutMs + P.reqHoldMs + P.reqUnderMs, finishAdvance);
      } else {
        setExitPhase('done-out');
        schedule(P.exitOutMs + P.exitHoldMs, () => setExitPhase('done-fade'));
        schedule(P.exitOutMs + P.exitHoldMs + P.exitFadeMs, finishAdvance);
      }
    },
    [currentItem, currentCard, hasChoice, exitPhase, session, onRateCard, schedule],
  );

  const pickOption = useCallback(
    (optionIdx: number) => {
      if (!currentItem || !currentOptions || picked !== null || exitPhase) return;
      const option = currentOptions[optionIdx];
      if (!option) return;
      setPicked(optionIdx);
      if (option.correct) {
        schedule(550, () => submitRating(option.rating));
      }
    },
    [currentItem, currentOptions, picked, exitPhase, schedule, submitRating],
  );

  const toggleFlag = useCallback(async () => {
    if (!currentItem || !currentCard) return;
    const nextFlagged = !currentCard.flagged;
    try {
      await onUpdateCard(currentCard, { flagged: nextFlagged });
    } catch {
      // Keep the card visible if the local write fails.
    }
  }, [currentItem, currentCard, onUpdateCard]);

  const copyCurrentCard = useCallback(async () => {
    if (!currentItem || !currentCard) return;
    const key = itemKey(currentItem);
    const ok: unknown = await copyCardToClipboard(currentCard);
    if (ok !== false) {
      setCopiedKey(key);
      schedule(1500, () => setCopiedKey((prev) => (prev === key ? null : prev)));
    }
  }, [currentItem, currentCard, schedule]);

  // Desktop keyboard shortcuts
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (editing || chatOpen) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      const target = e.target as HTMLElement | null;
      if (target?.closest('input, textarea, select, [contenteditable="true"]')) return;

      if (e.key === 'Escape') {
        e.preventDefault();
        onExit();
        return;
      }

      if (!currentItem || !currentCard || exitPhase) return;

      if (e.key === 'f' || e.key === 'F') {
        e.preventDefault();
        toggleFlag();
        return;
      }
      if (e.key === 'e' || e.key === 'E') {
        e.preventDefault();
        setEditing(currentCard);
        return;
      }
      if (e.key === 'c' || e.key === 'C') {
        e.preventDefault();
        copyCurrentCard();
        return;
      }

      if (hasChoice && currentOptions) {
        if (/^[1-4]$/.test(e.key)) {
          e.preventDefault();
          pickOption(Number(e.key) - 1);
          return;
        }
        if ((e.key === ' ' || e.key === 'Enter') && picked !== null) {
          e.preventDefault();
          const option = currentOptions[picked];
          if (option && !option.correct) submitRating(option.rating);
        }
        return;
      }

      if (e.key === ' ') {
        e.preventDefault();
        setShowBack((s) => !s);
        return;
      }

      if (showBack) {
        if (e.key === 'ArrowLeft' || e.key === '1') {
          e.preventDefault();
          submitRating('Again');
        } else if (e.key === '2') {
          e.preventDefault();
          submitRating('Hard');
        } else if (e.key === '3') {
          e.preventDefault();
          submitRating('Good');
        } else if (e.key === '4') {
          e.preventDefault();
          submitRating('Easy');
        }
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [
    editing,
    chatOpen,
    currentItem,
    currentCard,
    exitPhase,
    hasChoice,
    currentOptions,
    picked,
    showBack,
    onExit,
    toggleFlag,
    copyCurrentCard,
    pickOption,
    submitRating,
  ]);

  const cardStyleVars = (
    depth: number,
    isTop: boolean,
    exiting: ExitPhase | null,
  ): CSSProperties => {
    const style: Record<string, string | number> = {
      '--depth': depth,
    };
    if (isTop && dragging) {
      style['--drag-x'] = `${dragX}px`;
      style['--drag-rot'] = `${(dragX / 24).toFixed(1)}deg`;
    }
    if (exiting === 'req-under' && reqInfo) {
      const d = reqInfo.depth;
      let x = P.reqX;
      let y = P.reqY;
      let scale = P.reqScale;
      let rot = P.reqRot;
      let op = 0;
      if (reqInfo.reqCase === 2) {
        x = 0;
        y = 0;
        scale = 1;
        rot = 0;
        op = 1;
      } else if (reqInfo.reqCase === 3) {
        x = 0;
        rot = 0;
        y = d * P.peekY;
        scale = 1 - d * P.peekScale;
        op = 1 - d * P.peekOpacity;
      }
      style['--land-x'] = `${x}%`;
      style['--land-y'] = `${y}px`;
      style['--land-scale'] = scale;
      style['--land-rot'] = `${rot}deg`;
      style['--land-op'] = op;
    }
    return style as CSSProperties;
  };

  const handleTouchStart = (e: ReactTouchEvent) => {
    if (!showBack || hasChoice || editing || exitPhase || e.touches.length !== 1) return;
    // Never start a swipe gesture when tapping interactive buttons inside the card
    if ((e.target as HTMLElement | null)?.closest('button, a, input, textarea')) return;
    const t = e.touches[0];
    dragStartRef.current = { x: t.clientX, y: t.clientY, axis: null };
  };

  const handleTouchMove = (e: ReactTouchEvent) => {
    const start = dragStartRef.current;
    if (!start || !showBack || exitPhase || e.touches.length !== 1) return;
    const t = e.touches[0];
    const dx = t.clientX - start.x;
    const dy = t.clientY - start.y;

    if (start.axis === null) {
      if (Math.abs(dx) < 12 && Math.abs(dy) < 12) return;
      start.axis = Math.abs(dx) > Math.abs(dy) ? 'x' : 'y';
      if (start.axis === 'x') setDragging(true);
    }

    if (start.axis === 'x') {
      setDragX(dx);
    }
  };

  const handleTouchEnd = () => {
    const start = dragStartRef.current;
    if (!start) return;
    const dx = start.axis === 'x' ? dragX : 0;
    dragStartRef.current = null;
    setDragging(false);
    setDragX(0);
    if (dx <= -90) {
      submitRating('Again');
    } else if (dx >= 90) {
      submitRating('Good');
    }
  };

  const completedCount = session.hard_count + session.good_count + session.easy_count;
  const remaining = session.items.length;
  const totalCards = completedCount + remaining;
  const progressPct = totalCards > 0 ? Math.round((completedCount / totalCards) * 100) : 0;
  const pickedOption = picked !== null && currentOptions ? currentOptions[picked] : undefined;

  return (
    <div className="w-full max-w-2xl mx-auto px-4 pt-3 pb-8 flex flex-col overflow-x-clip">
      {/* Session Header */}
      <div className="mb-5">
        <div className="flex items-center justify-between gap-2 mb-3">
          <button
            type="button"
            onClick={onExit}
            className="inline-flex items-center gap-1 text-sm font-medium text-neutral-600 dark:text-neutral-300 hover:text-neutral-900 dark:hover:text-white py-1"
          >
            <ArrowLeft className="size-4" />
            Back
          </button>
          <h2 className="text-sm sm:text-base font-semibold text-neutral-800 dark:text-neutral-200 truncate">
            {deckName}
          </h2>
          <button
            type="button"
            onClick={() => onComplete(statsFromSession(session))}
            className="px-3 py-1 rounded-md text-xs font-semibold bg-neutral-100 dark:bg-neutral-800 text-neutral-700 dark:text-neutral-200 border border-neutral-200 dark:border-neutral-700"
          >
            End
          </button>
        </div>

        {/* Progress Bar */}
        <div className="flex justify-between text-xs font-medium text-neutral-500 dark:text-neutral-400 mb-1.5 tabular-nums">
          <span>
            Progress: {completedCount} / {totalCards}
          </span>
          <span>Remaining: {remaining}</span>
        </div>
        <div className="w-full h-1.5 bg-neutral-100 dark:bg-neutral-800 rounded-full overflow-hidden">
          <div
            className="h-full bg-green-600 dark:bg-green-500 rounded-full transition-all duration-300"
            style={{ width: `${progressPct}%` }}
          />
        </div>
      </div>

      {/* Stacked Card Deck */}
      <div className="deck-stage">
        <div className="deck">
          {displayItems.map((entry) => {
            const card = entry.card;
            if (!card) return null;
            const isTop = entry.index === 0;
            const promptText = entry.item.reversed ? card.back : card.front;
            const answerText = entry.item.reversed ? card.front : card.back;
            const swipeHint =
              isTop && dragging && Math.abs(dragX) > 45
                ? dragX < 0
                  ? 'Again'
                  : 'Good'
                : null;

            return (
              <div
                key={entry.item.card_uuid}
                className="deck-card"
                style={cardStyleVars(entry.depth, isTop, entry.exiting)}
                data-top={isTop ? 'true' : 'false'}
                data-exiting={entry.exiting || undefined}
                data-dragging={isTop && dragging ? 'true' : undefined}
                onTouchStart={isTop ? handleTouchStart : undefined}
                onTouchMove={isTop ? handleTouchMove : undefined}
                onTouchEnd={isTop ? handleTouchEnd : undefined}
                onTouchCancel={isTop ? handleTouchEnd : undefined}
              >
                {/* Swipe badge overlay */}
                {swipeHint && (
                  <div
                    className={`pointer-events-none absolute top-4 left-1/2 -translate-x-1/2 z-20 rounded-full px-3 py-1 text-xs font-bold uppercase tracking-wider text-white shadow ${
                      swipeHint === 'Again' ? 'bg-red-500' : 'bg-amber-500'
                    }`}
                  >
                    {swipeHint}
                  </div>
                )}

                {/* Card top utility bar */}
                <div className="flex items-center justify-between gap-2 mb-3 shrink-0">
                  <span className="text-[11px] font-semibold uppercase tracking-[0.14em] text-neutral-400 dark:text-neutral-500">
                    {showBack && isTop
                      ? entry.item.reversed
                        ? 'Front'
                        : 'Back'
                      : entry.item.reversed
                        ? 'Back (Reverse)'
                        : 'Front'}
                  </span>
                  <div className="flex items-center gap-1">
                    {isTop && <AskCardButton onClick={() => onAskCard(card)} />}
                    {isTop && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          copyCurrentCard();
                        }}
                        title="Copy card for LLM (c)"
                        className={`p-1.5 rounded-md transition-colors hover:bg-neutral-100 dark:hover:bg-neutral-800 ${
                          copiedKey === itemKey(entry.item)
                            ? 'text-green-600 dark:text-green-400'
                            : 'text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100'
                        }`}
                      >
                        {copiedKey === itemKey(entry.item) ? (
                          <Check className="size-3.5" />
                        ) : (
                          <Copy className="size-3.5" />
                        )}
                      </button>
                    )}
                    {isTop && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          setEditing(card);
                        }}
                        title="Edit card (e)"
                        className="p-1.5 rounded-md text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100 hover:bg-neutral-100 dark:hover:bg-neutral-800"
                      >
                        <Pencil className="size-3.5" />
                      </button>
                    )}
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        if (isTop) toggleFlag();
                      }}
                      title={card.flagged ? 'Unflag (f)' : 'Flag for follow-up (f)'}
                      className={`p-1.5 rounded-md transition-colors ${
                        card.flagged
                          ? 'text-orange-500 dark:text-orange-400'
                          : 'text-neutral-300 dark:text-neutral-600 hover:text-neutral-500'
                      }`}
                    >
                      <Flag className={`size-4 ${card.flagged ? 'fill-current' : ''}`} />
                    </button>
                  </div>
                </div>

                {/* Subtle tag pills for context (e.g. #slang, #food) */}
                {isTop && card.tags.length > 0 && (
                  <div className="flex flex-wrap gap-1.5 mb-2 shrink-0">
                    {card.tags.map((tag) => (
                      <span
                        key={tag}
                        className="text-[11px] font-medium px-2 py-0.5 rounded-full bg-neutral-100/80 dark:bg-neutral-800/80 text-neutral-500 dark:text-neutral-400"
                      >
                        #{tag}
                      </span>
                    ))}
                  </div>
                )}

                {/* Card face body */}
                {isTop && !showBack && (
                  <div className="flex-1 flex flex-col min-h-0">
                    <div
                      className="flex-1 overflow-y-auto cursor-pointer flex items-center"
                      onClick={() => {
                        if (!hasChoice && !exitPhase) setShowBack(true);
                      }}
                    >
                      <CardContent
                        content={promptText}
                        cardStyle={cardStyle}
                        className="card-text w-full"
                      />
                    </div>

                    {/* Multiple choice options */}
                    {hasChoice && currentOptions ? (
                      <div className="shrink-0 mt-4 flex flex-col gap-2.5">
                        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                          {currentOptions.map((opt, oi) => {
                            let cls =
                              'bg-white dark:bg-neutral-800 border-neutral-200 dark:border-neutral-700 text-neutral-800 dark:text-neutral-100 hover:border-neutral-400';
                            if (picked !== null) {
                              if (opt.correct) {
                                cls =
                                  'bg-emerald-50 dark:bg-emerald-950/70 border-emerald-500 text-emerald-900 dark:text-emerald-100';
                              } else if (oi === picked) {
                                cls =
                                  'bg-red-50 dark:bg-red-950/70 border-red-500 text-red-900 dark:text-red-100';
                              } else {
                                cls =
                                  'bg-white dark:bg-neutral-800 border-neutral-200 dark:border-neutral-700 opacity-45';
                              }
                            }
                            return (
                              <button
                                key={oi}
                                type="button"
                                disabled={picked !== null}
                                onClick={(e) => {
                                  e.stopPropagation();
                                  pickOption(oi);
                                }}
                                className={`flex items-center gap-2.5 rounded-lg border px-3 py-2.5 text-left text-sm font-medium transition-colors ${cls}`}
                              >
                                <span className="hidden sm:inline-flex items-center justify-center size-5 rounded border border-current/25 text-[11px] font-mono shrink-0">
                                  {oi + 1}
                                </span>
                                <CardContent
                                  content={opt.content}
                                  cardStyle={cardStyle}
                                  className="text-sm leading-snug"
                                />
                              </button>
                            );
                          })}
                        </div>
                        {pickedOption && !pickedOption.correct && (
                          <button
                            type="button"
                            onClick={() => submitRating(pickedOption.rating)}
                            className="w-full py-3 rounded-lg bg-neutral-800 dark:bg-neutral-200 text-white dark:text-neutral-900 text-sm font-semibold"
                          >
                            Continue
                          </button>
                        )}
                      </div>
                    ) : (
                      <div className="shrink-0 mt-4 flex flex-col items-center gap-2">
                        <button
                          type="button"
                          onClick={() => setShowBack(true)}
                          disabled={!!exitPhase}
                          className="w-full sm:w-auto sm:min-w-44 py-3.5 sm:py-2.5 px-6 rounded-xl bg-neutral-800 hover:bg-neutral-900 dark:bg-neutral-200 dark:hover:bg-white text-white dark:text-neutral-900 font-semibold text-sm transition-colors"
                        >
                          Show Answer
                        </button>
                        <p className="hidden sm:block text-[11px] text-neutral-400">
                          Space to flip &middot; f to flag &middot; e to edit
                        </p>
                      </div>
                    )}
                  </div>
                )}

                {/* Answer Face */}
                {isTop && showBack && (
                  <div className="face-answer flex-1 flex flex-col min-h-0">
                    <div
                      className="flex-1 overflow-y-auto cursor-pointer flex flex-col justify-center gap-3"
                      onClick={() => {
                        if (!exitPhase) setShowBack(false);
                      }}
                    >
                      <div className="text-xs text-neutral-400 dark:text-neutral-500 border-b border-neutral-100 dark:border-neutral-800 pb-2">
                        {promptText}
                      </div>
                      <CardContent
                        content={answerText}
                        cardStyle={cardStyle}
                        className="card-text w-full"
                      />
                    </div>

                    <div className="shrink-0 mt-4 flex flex-col items-center gap-2">
                      <div className="grid grid-cols-4 gap-2 w-full">
                        {(
                          [
                            {
                              rating: 'Again' as RatingName,
                              bg: 'bg-red-500 hover:bg-red-600 dark:bg-red-600 dark:hover:bg-red-500',
                            },
                            {
                              rating: 'Hard' as RatingName,
                              bg: 'bg-orange-500 hover:bg-orange-600 dark:bg-orange-600 dark:hover:bg-orange-500',
                            },
                            {
                              rating: 'Good' as RatingName,
                              bg: 'bg-amber-500 hover:bg-amber-600 dark:bg-amber-600 dark:hover:bg-amber-500',
                            },
                            {
                              rating: 'Easy' as RatingName,
                              bg: 'bg-green-600 hover:bg-green-700 dark:bg-green-700 dark:hover:bg-green-600',
                            },
                          ] as const
                        ).map((btn) => (
                          <button
                            key={btn.rating}
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              submitRating(btn.rating);
                            }}
                            className={`flex flex-col items-center justify-center rounded-xl py-2.5 px-1 text-white font-semibold transition-colors active:scale-[0.97] ${btn.bg}`}
                          >
                            <span className="text-sm leading-tight">{btn.rating}</span>
                            <span className="text-[11px] opacity-85 font-normal tabular-nums">
                              {intervals ? intervals[btn.rating] : ''}
                            </span>
                          </button>
                        ))}
                      </div>
                      <p className="hidden sm:block text-[11px] text-neutral-400">
                        1&ndash;4 to grade &middot; &larr; = Again &middot; Space to flip
                      </p>
                      <p className="sm:hidden text-[11px] text-neutral-400">
                        Swipe left = Again &middot; Swipe right = Good
                      </p>
                    </div>
                  </div>
                )}
              </div>
            );
          })}
        </div>
      </div>

      {/* Inline quick-edit modal */}
      <CardEditModal
        open={!!editing}
        card={editing}
        allTags={allTags}
        cardStyle={cardStyle}
        onClose={() => setEditing(null)}
        onAskCard={onAskCard}
        onSave={async (data) => {
          if (editing) await onUpdateCard(editing, data);
        }}
        onDelete={editing ? () => onDeleteCard(editing.uuid) : undefined}
      />
    </div>
  );
}
