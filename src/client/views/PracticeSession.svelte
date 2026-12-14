<script lang="ts">
  import { ArrowLeft, Check, Copy, Flag, Pencil, Sparkle, Volume2 } from 'lucide-svelte';
  import CardContent from '../components/CardContent.svelte';
  import { copyCardToClipboard } from '../lib/clipboard.js';
  import {
    choiceBuildOptions,
    fsrsPreviewIntervals,
    practiceAdvanceSession,
    type CardRecord,
    type CardStyle,
    type ChoiceOption,
    type RatingName,
    type ReviewMode,
    type StudySession,
  } from '../../shared/core.js';

  interface Props {
    session: StudySession;
    cards: CardRecord[];
    cardStyle: CardStyle;
    speechLang: string;
    online: boolean;
    onRate: (card: CardRecord, rating: RatingName, mode: ReviewMode) => Promise<CardRecord>;
    onToggleFlag: (card: CardRecord) => Promise<CardRecord>;
    onEditCard: (card: CardRecord) => void;
    onAskCard: (card: CardRecord) => void;
    onSessionUpdate: (next: StudySession) => void;
    onExit: () => void;
  }

  let {
    session,
    cards,
    cardStyle,
    speechLang,
    online,
    onRate,
    onToggleFlag,
    onEditCard,
    onAskCard,
    onSessionUpdate,
    onExit,
  }: Props = $props();

  const RATINGS: { rating: RatingName; key: string; bg: string }[] = [
    {
      rating: 'Again',
      key: '1',
      bg: 'bg-red-500 hover:bg-red-600 dark:bg-red-600 dark:hover:bg-red-500',
    },
    {
      rating: 'Hard',
      key: '2',
      bg: 'bg-orange-500 hover:bg-orange-600 dark:bg-orange-600 dark:hover:bg-orange-500',
    },
    {
      rating: 'Good',
      key: '3',
      bg: 'bg-amber-500 hover:bg-amber-600 dark:bg-amber-600 dark:hover:bg-amber-500',
    },
    {
      rating: 'Easy',
      key: '4',
      bg: 'bg-green-600 hover:bg-green-700 dark:bg-green-700 dark:hover:bg-green-600',
    },
  ];

  let revealed = $state(false);
  let picked = $state<number | null>(null);
  let submitting = $state(false);
  let copied = $state(false);
  let flagOverride = $state<boolean | null>(null);
  let copyTimer: ReturnType<typeof setTimeout> | null = null;
  let choiceTimer: ReturnType<typeof setTimeout> | null = null;

  const currentItem = $derived(session.items[0] ?? null);
  const currentCard = $derived(
    currentItem ? (cards.find((card) => card.uuid === currentItem.card_uuid) ?? null) : null,
  );
  const currentKey = $derived(
    currentItem
      ? `${currentItem.card_uuid}:${currentItem.reversed ? 'r' : 'f'}:${currentItem.choice ? 'c' : 'f'}:${session.items.length}:${session.again_count}:${session.hard_count}:${session.good_count}:${session.easy_count}`
      : '',
  );

  const promptText = $derived(
    currentItem && currentCard
      ? currentItem.reversed
        ? currentCard.back
        : currentCard.front
      : '',
  );
  const answerText = $derived(
    currentItem && currentCard
      ? currentItem.reversed
        ? currentCard.front
        : currentCard.back
      : '',
  );

  function choiceSeed(card: CardRecord, reversed: boolean): number {
    // Deterministic per-card seed so options stay stable across re-renders.
    const key = `${card.uuid}:${reversed ? 'r' : 'f'}`;
    let hash = 2166136261;
    for (let i = 0; i < key.length; i += 1) {
      hash = Math.imul(hash ^ key.charCodeAt(i), 16777619);
    }
    return hash >>> 0;
  }

  const choiceOptions = $derived<ChoiceOption[] | null>(
    currentItem && currentCard && currentItem.choice
      ? choiceBuildOptions(
          currentCard,
          cards,
          currentItem.reversed,
          choiceSeed(currentCard, currentItem.reversed),
        )
      : null,
  );
  const options = $derived(choiceOptions ?? []);
  const isChoice = $derived(choiceOptions !== null);

  const intervals = $derived(currentCard ? fsrsPreviewIntervals(currentCard, Date.now()) : null);

  const completed = $derived(session.hard_count + session.good_count + session.easy_count);
  const remaining = $derived(session.items.length);
  const total = $derived(completed + remaining);
  const progressPct = $derived(total > 0 ? Math.round((completed / total) * 100) : 0);

  const effectiveFlag = $derived(flagOverride ?? currentCard?.flagged ?? false);
  const fontClass = $derived(
    cardStyle === 'serif'
      ? 'card-font-serif'
      : cardStyle === 'mono'
        ? 'card-font-mono'
        : 'card-font-sans',
  );

  // Reset per-card interaction state and clear timers when moving to a new card.
  $effect(() => {
    currentKey;
    revealed = false;
    picked = null;
    copied = false;
    flagOverride = null;
    if (copyTimer !== null) {
      clearTimeout(copyTimer);
      copyTimer = null;
    }
    if (choiceTimer !== null) {
      clearTimeout(choiceTimer);
      choiceTimer = null;
    }
    return () => {
      if (copyTimer !== null) clearTimeout(copyTimer);
      if (choiceTimer !== null) clearTimeout(choiceTimer);
    };
  });

  async function submitRating(rating: RatingName) {
    if (submitting || !currentItem || !currentCard) return;
    const card = currentCard;
    const mode: ReviewMode = currentItem.choice && choiceOptions !== null ? 'choice' : 'flashcard';
    submitting = true;
    try {
      await onRate(card, rating, mode);
    } catch {
      // Offline-first UI should still advance the local session queue.
    }
    const next = practiceAdvanceSession(session, rating);
    submitting = false;
    onSessionUpdate(next);
  }

  function pickOption(index: number) {
    if (submitting || picked !== null || !currentItem || !currentCard || !isChoice) return;
    const option = options[index];
    if (!option) return;
    picked = index;

    if (option.correct) {
      const key = currentKey;
      const rating = option.rating;
      if (choiceTimer !== null) clearTimeout(choiceTimer);
      choiceTimer = setTimeout(() => {
        choiceTimer = null;
        if (currentKey === key) {
          void submitRating(rating);
        }
      }, 550);
    }
  }

  function continueWrongChoice() {
    if (submitting || picked === null) return;
    const option = options[picked];
    if (option && !option.correct) {
      void submitRating(option.rating);
    }
  }

  async function toggleFlag() {
    if (!currentCard) return;
    const card = currentCard;
    const next = !effectiveFlag;
    flagOverride = next;
    try {
      await onToggleFlag(card);
    } catch {
      flagOverride = card.flagged;
    }
  }

  async function copyCard() {
    if (!currentCard) return;
    const ok = await copyCardToClipboard(currentCard);
    if (!ok) return;
    copied = true;
    if (copyTimer !== null) clearTimeout(copyTimer);
    copyTimer = setTimeout(() => {
      copied = false;
      copyTimer = null;
    }, 1500);
  }

  function speak() {
    if (typeof window === 'undefined' || typeof window.speechSynthesis === 'undefined') return;
    const text = revealed ? answerText : promptText;
    if (!text.trim()) return;
    window.speechSynthesis.cancel();
    const utterance = new SpeechSynthesisUtterance(text);
    utterance.lang = speechLang || 'en-US';
    window.speechSynthesis.speak(utterance);
  }

  function handleKeydown(event: KeyboardEvent) {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const key = event.key;

    if (key === 'Escape') {
      event.preventDefault();
      onExit();
      return;
    }

    if (!currentItem || !currentCard) return;

    if (key === 'f' || key === 'F') {
      event.preventDefault();
      void toggleFlag();
      return;
    }
    if (key === 's' || key === 'S') {
      event.preventDefault();
      speak();
      return;
    }
    if (key === 'c' || key === 'C') {
      event.preventDefault();
      void copyCard();
      return;
    }
    if (key === 'e' || key === 'E') {
      event.preventDefault();
      onEditCard(currentCard);
      return;
    }
    if (key === 'a' || key === 'A') {
      if (online) {
        event.preventDefault();
        onAskCard(currentCard);
      }
      return;
    }

    if (isChoice) {
      if (key >= '1' && key <= '4') {
        event.preventDefault();
        pickOption(Number(key) - 1);
        return;
      }
      if (picked !== null && !options[picked]?.correct && (key === ' ' || key === 'Enter')) {
        event.preventDefault();
        continueWrongChoice();
      }
      return;
    }

    if (key === ' ' || key === 'Enter') {
      if (!revealed) {
        event.preventDefault();
        revealed = true;
      } else if (key === ' ') {
        event.preventDefault();
        revealed = false;
      }
      return;
    }

    if (!revealed || submitting) return;

    if (key === '1' || key === 'ArrowLeft') {
      event.preventDefault();
      void submitRating('Again');
    } else if (key === '2') {
      event.preventDefault();
      void submitRating('Hard');
    } else if (key === '3') {
      event.preventDefault();
      void submitRating('Good');
    } else if (key === '4') {
      event.preventDefault();
      void submitRating('Easy');
    }
  }
</script>

<svelte:window onkeydown={handleKeydown} />

<div class="w-full max-w-2xl mx-auto px-4 pt-3 pb-8 flex flex-col overflow-x-clip">
  <!-- Session header -->
  <div class="mb-5">
    <div class="flex items-center justify-between gap-2 mb-3">
      <button
        type="button"
        onclick={onExit}
        class="inline-flex items-center gap-1 text-sm font-medium text-neutral-600 dark:text-neutral-300 hover:text-neutral-900 dark:hover:text-white py-1"
      >
        <ArrowLeft class="size-4" />
        Exit
      </button>
      <div class="flex items-center gap-1.5 min-w-0">
        {#if session.tags.length > 0}
          {#each session.tags as tag (tag)}
            <span class="truncate text-[11px] font-medium px-2 py-0.5 rounded-full bg-neutral-100 dark:bg-neutral-800 text-neutral-500 dark:text-neutral-400">
              #{tag}
            </span>
          {/each}
        {:else}
          <span class="text-sm font-semibold text-neutral-800 dark:text-neutral-200 truncate">
            Practice session
          </span>
        {/if}
      </div>
      <span class="text-xs font-medium text-neutral-500 dark:text-neutral-400 tabular-nums shrink-0">
        {remaining} left
      </span>
    </div>

    <!-- Progress bar -->
    <div class="flex justify-between text-xs font-medium text-neutral-500 dark:text-neutral-400 mb-1.5 tabular-nums">
      <span>Progress: {completed} / {total}</span>
      <span>Remaining: {remaining}</span>
    </div>
    <div class="w-full h-1.5 bg-neutral-100 dark:bg-neutral-800 rounded-full overflow-hidden">
      <div
        class="h-full bg-green-600 dark:bg-green-500 rounded-full transition-all duration-300"
        style={`width: ${progressPct}%`}
      ></div>
    </div>
  </div>

  {#if !currentItem || !currentCard}
    <div class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-8 text-center shadow-sm">
      <h2 class="text-lg font-semibold text-neutral-900 dark:text-neutral-100">
        Session complete
      </h2>
      <p class="mt-1 text-sm text-neutral-500 dark:text-neutral-400">
        There are no more cards in this session.
      </p>
      <button
        type="button"
        onclick={onExit}
        class="mt-5 inline-flex items-center justify-center rounded-xl bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 px-5 py-2.5 text-sm font-semibold"
      >
        Back to Practice
      </button>
    </div>
  {:else}
    <div
      class={`rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 shadow-[0_12px_32px_-14px_rgba(0,0,0,0.16)] dark:shadow-[0_12px_32px_-14px_rgba(0,0,0,0.6)] p-5 sm:p-7 flex flex-col min-h-[400px] ${fontClass}`}
    >
      <!-- Card toolbar -->
      <div class="flex items-center justify-between gap-2 mb-3 shrink-0">
        <span class="text-[11px] font-semibold uppercase tracking-[0.14em] text-neutral-400 dark:text-neutral-500">
          {#if isChoice}
            Multiple choice
          {:else if revealed}
            {currentItem.reversed ? 'Front' : 'Back'}
          {:else}
            {currentItem.reversed ? 'Back (Reverse)' : 'Front'}
          {/if}
        </span>
        <div class="flex items-center gap-0.5">
          <button
            type="button"
            onclick={() => onAskCard(currentCard)}
            disabled={!online}
            title={online ? 'Ask AI (a)' : 'Ask AI requires a connection'}
            aria-label="Ask AI"
            class="p-1.5 rounded-md text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100 hover:bg-neutral-100 dark:hover:bg-neutral-800 disabled:opacity-35 disabled:cursor-not-allowed disabled:hover:bg-transparent"
          >
            <Sparkle class="size-3.5" />
          </button>
          <button
            type="button"
            onclick={speak}
            title="Read aloud (s)"
            aria-label="Read aloud"
            class="p-1.5 rounded-md text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100 hover:bg-neutral-100 dark:hover:bg-neutral-800"
          >
            <Volume2 class="size-3.5" />
          </button>
          <button
            type="button"
            onclick={copyCard}
            title="Copy card for LLM (c)"
            aria-label="Copy card"
            class={`p-1.5 rounded-md transition-colors hover:bg-neutral-100 dark:hover:bg-neutral-800 ${
              copied
                ? 'text-green-600 dark:text-green-400'
                : 'text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100'
            }`}
          >
            {#if copied}
              <Check class="size-3.5" />
            {:else}
              <Copy class="size-3.5" />
            {/if}
          </button>
          <button
            type="button"
            onclick={() => onEditCard(currentCard)}
            title="Edit card (e)"
            aria-label="Edit card"
            class="p-1.5 rounded-md text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-100 hover:bg-neutral-100 dark:hover:bg-neutral-800"
          >
            <Pencil class="size-3.5" />
          </button>
          <button
            type="button"
            onclick={() => void toggleFlag()}
            title={effectiveFlag ? 'Unflag (f)' : 'Flag for follow-up (f)'}
            aria-label={effectiveFlag ? 'Unflag card' : 'Flag card'}
            class={`p-1.5 rounded-md transition-colors hover:bg-neutral-100 dark:hover:bg-neutral-800 ${
              effectiveFlag
                ? 'text-orange-500 dark:text-orange-400'
                : 'text-neutral-300 dark:text-neutral-600 hover:text-neutral-500'
            }`}
          >
            <Flag class={`size-4 ${effectiveFlag ? 'fill-current' : ''}`} />
          </button>
        </div>
      </div>

      <!-- Tag pills -->
      {#if currentCard.tags.length > 0}
        <div class="flex flex-wrap gap-1.5 mb-2 shrink-0">
          {#each currentCard.tags as tag (tag)}
            <span class="text-[11px] font-medium px-2 py-0.5 rounded-full bg-neutral-100/80 dark:bg-neutral-800/80 text-neutral-500 dark:text-neutral-400">
              #{tag}
            </span>
          {/each}
        </div>
      {/if}

      {#if isChoice}
        <!-- Multiple-choice mode -->
        <div class="flex-1 flex flex-col min-h-0">
          <div class="flex-1 overflow-y-auto flex items-center py-1">
            <CardContent content={promptText} style={cardStyle} class="card-text w-full" />
          </div>

          <div class="shrink-0 mt-4 flex flex-col gap-2.5">
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-2">
              {#each options as option, index (index)}
                {@const isPicked = picked === index}
                {@const showResult = picked !== null}
                <button
                  type="button"
                  disabled={picked !== null || submitting}
                  onclick={() => pickOption(index)}
                  class={`flex items-center gap-2.5 rounded-lg border px-3 py-2.5 text-left text-sm font-medium transition-colors ${
                    showResult
                      ? option.correct
                        ? 'bg-emerald-50 dark:bg-emerald-950/70 border-emerald-500 text-emerald-900 dark:text-emerald-100'
                        : isPicked
                          ? 'bg-red-50 dark:bg-red-950/70 border-red-500 text-red-900 dark:text-red-100'
                          : 'bg-white dark:bg-neutral-800 border-neutral-200 dark:border-neutral-700 opacity-45'
                      : 'bg-white dark:bg-neutral-800 border-neutral-200 dark:border-neutral-700 text-neutral-800 dark:text-neutral-100 hover:border-neutral-400'
                  }`}
                >
                  <span class="hidden sm:inline-flex items-center justify-center size-5 rounded border border-current/25 text-[11px] font-mono shrink-0">
                    {index + 1}
                  </span>
                  <CardContent
                    content={option.content}
                    style={cardStyle}
                    class="text-sm leading-snug"
                  />
                </button>
              {/each}
            </div>

            {#if picked !== null}
              {#if options[picked]?.correct}
                <p class="text-center text-xs font-medium text-emerald-700 dark:text-emerald-300">
                  Correct!
                </p>
              {:else}
                <button
                  type="button"
                  disabled={submitting}
                  onclick={continueWrongChoice}
                  class="w-full py-3 rounded-lg bg-neutral-800 dark:bg-neutral-200 text-white dark:text-neutral-900 text-sm font-semibold disabled:opacity-50"
                >
                  Continue
                </button>
              {/if}
            {/if}
          </div>
        </div>
      {:else if !revealed}
        <!-- Flashcard front -->
        <div class="flex-1 flex flex-col min-h-0">
          <div
            role="button"
            tabindex="0"
            onclick={() => (revealed = true)}
            onkeydown={(event) => {
              if (event.key === ' ' || event.key === 'Enter') {
                event.preventDefault();
                event.stopPropagation();
                revealed = true;
              }
            }}
            class="flex-1 overflow-y-auto cursor-pointer flex items-center py-1 focus:outline-none"
          >
            <CardContent content={promptText} style={cardStyle} class="card-text w-full" />
          </div>

          <div class="shrink-0 mt-4 flex flex-col items-center gap-2">
            <button
              type="button"
              onclick={() => (revealed = true)}
              class="w-full sm:w-auto sm:min-w-44 py-3.5 sm:py-2.5 px-6 rounded-xl bg-neutral-800 hover:bg-neutral-900 dark:bg-neutral-200 dark:hover:bg-white text-white dark:text-neutral-900 font-semibold text-sm transition-colors"
            >
              Show Answer
            </button>
            <p class="hidden sm:block text-[11px] text-neutral-400">
              Space or Enter to reveal &middot; f to flag &middot; s to speak &middot; c to copy &middot; e to edit
            </p>
          </div>
        </div>
      {:else}
        <!-- Flashcard back -->
        <div class="face-answer flex-1 flex flex-col min-h-0">
          <div class="flex-1 overflow-y-auto flex flex-col justify-center gap-3 py-1">
            <div class="text-xs text-neutral-400 dark:text-neutral-500 border-b border-neutral-100 dark:border-neutral-800 pb-2">
              <CardContent content={promptText} style={cardStyle} class="text-xs" />
            </div>
            <div
              role="button"
              tabindex="0"
              onclick={() => (revealed = false)}
              onkeydown={(event) => {
                if (event.key === ' ' || event.key === 'Enter') {
                  event.preventDefault();
                  event.stopPropagation();
                  revealed = false;
                }
              }}
              class="cursor-pointer focus:outline-none"
            >
              <CardContent content={answerText} style={cardStyle} class="card-text w-full" />
            </div>
          </div>

          <div class="shrink-0 mt-4 flex flex-col items-center gap-2">
            <div class="grid grid-cols-4 gap-2 w-full">
              {#each RATINGS as btn (btn.rating)}
                <button
                  type="button"
                  disabled={submitting}
                  onclick={() => void submitRating(btn.rating)}
                  class={`flex flex-col items-center justify-center rounded-xl py-2.5 px-1 text-white font-semibold transition-colors active:scale-[0.97] disabled:opacity-60 ${btn.bg}`}
                >
                  <span class="text-sm leading-tight">{btn.rating}</span>
                  <span class="text-[11px] opacity-85 font-normal tabular-nums">
                    {intervals ? intervals[btn.rating] : ''}
                  </span>
                </button>
              {/each}
            </div>
            <p class="hidden sm:block text-[11px] text-neutral-400">
              1&ndash;4 to grade &middot; &larr; = Again &middot; Space to flip
            </p>
          </div>
        </div>
      {/if}
    </div>
  {/if}
</div>
