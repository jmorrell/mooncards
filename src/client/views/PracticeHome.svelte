<script lang="ts">
  import { Flame, LoaderCircle, Play, Sparkles, WifiOff } from 'lucide-svelte';
  import {
    cardBucket,
    computeTagSummaries,
    practiceReadyCount,
    type CardRecord,
    type DailyActivity,
    type PracticeConfig,
    type QueueMode,
  } from '../../shared/core.js';

  interface Props {
    cards: CardRecord[];
    activity: DailyActivity[];
    onStartSession: (config: PracticeConfig, ahead?: boolean) => void;
    onNewCard: () => void;
    onSeedStarter: () => Promise<void>;
    seeding: boolean;
    online: boolean;
  }

  let {
    cards,
    activity,
    onStartSession,
    onNewCard,
    onSeedStarter,
    seeding,
    online,
  }: Props = $props();

  const CARD_COUNTS = [5, 10, 20, 50] as const;
  const QUEUE_MODES: { id: QueueMode; label: string }[] = [
    { id: 'mix', label: 'Mix due & new' },
    { id: 'due-first', label: 'Due first' },
    { id: 'new-only', label: 'New only' },
  ];

  let selectedTags = $state<string[]>([]);
  let cardCount = $state(20);
  let reverseCards = $state(false);
  let multipleChoice = $state(false);
  let shuffle = $state(true);
  let queueMode = $state<QueueMode>('mix');
  let seedError = $state('');

  const tagSummaries = $derived(computeTagSummaries(cards, Date.now(), false));

  // Drop selected tags that no longer exist on any card.
  $effect(() => {
    const valid = new Set(tagSummaries.map((tag) => tag.name));
    if (selectedTags.some((tag) => !valid.has(tag))) {
      selectedTags = selectedTags.filter((tag) => valid.has(tag));
    }
  });

  // Multiple choice is available when one tag is selected, or with the
  // general deck (no tag filter).
  const choiceAvailable = $derived(selectedTags.length <= 1);

  $effect(() => {
    if (!choiceAvailable && multipleChoice) {
      multipleChoice = false;
    }
  });

  const config = $derived<PracticeConfig>({
    selected_tags: selectedTags,
    card_count: cardCount,
    reverse_cards: reverseCards,
    multiple_choice: multipleChoice && choiceAvailable,
    shuffle,
    queue_mode: queueMode,
  });

  const readyCount = $derived(practiceReadyCount(cards, config, Date.now()));

  const poolCards = $derived(
    selectedTags.length === 0
      ? cards
      : cards.filter((card) => card.tags.some((tag) => selectedTags.includes(tag))),
  );

  const counts = $derived.by(() => {
    const now = Date.now();
    let due = 0;
    let fresh = 0;
    for (const card of poolCards) {
      const bucket = cardBucket(card, now);
      if (bucket === 'due') due += 1;
      else if (bucket === 'new') fresh += 1;
    }
    return { due, fresh, total: poolCards.length };
  });

  // Subtle recent activity pill: active days among the last 7 UTC days.
  const activeDaysLast7 = $derived.by(() => {
    const active = new Set(
      activity.filter((entry) => entry.count > 0).map((entry) => entry.date),
    );
    const now = new Date();
    let days = 0;
    for (let offset = 0; offset < 7; offset += 1) {
      const day = new Date(
        Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - offset),
      );
      if (active.has(day.toISOString().slice(0, 10))) days += 1;
    }
    return days;
  });

  function toggleTag(name: string) {
    if (selectedTags.includes(name)) {
      selectedTags = selectedTags.filter((tag) => tag !== name);
    } else {
      selectedTags = [...selectedTags, name];
    }
  }

  async function handleSeed() {
    seedError = '';
    try {
      await onSeedStarter();
    } catch (err) {
      seedError = err instanceof Error ? err.message : 'Could not load the starter deck.';
    }
  }

  function startPractice(ahead = false) {
    onStartSession(config, ahead);
  }
</script>

{#if cards.length === 0}
  <div class="px-4 py-10 sm:py-16 w-full max-w-xl mx-auto flex flex-col items-center text-center gap-6">
    <div class="size-14 rounded-2xl bg-green-50 dark:bg-green-950/50 border border-green-200 dark:border-green-900 flex items-center justify-center text-green-600 dark:text-green-400">
      <Sparkles class="size-7" />
    </div>
    <div>
      <h1 class="text-2xl font-bold text-neutral-900 dark:text-neutral-100">
        Your deck is ready
      </h1>
      <p class="mt-2 text-sm text-neutral-600 dark:text-neutral-400 max-w-md">
        Add a card manually, or load the starter travel pack to start practicing right away.
      </p>
    </div>

    {#if seedError}
      <div
        role="alert"
        class="w-full text-sm text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/50 border border-red-200 dark:border-red-900 rounded-lg px-3 py-2"
      >
        {seedError}
      </div>
    {/if}

    <div class="w-full flex flex-col sm:flex-row gap-3">
      <button
        type="button"
        disabled={seeding || !online}
        onclick={handleSeed}
        class="flex-1 inline-flex items-center justify-center gap-2 px-4 py-3.5 rounded-lg bg-green-600 hover:bg-green-700 text-white font-semibold text-sm transition-colors disabled:opacity-50"
      >
        {#if seeding}
          <LoaderCircle class="size-4 animate-spin" />
          Loading starter cards…
        {:else}
          <Sparkles class="size-4" />
          Load Starter Deck
        {/if}
      </button>
      <button
        type="button"
        onclick={onNewCard}
        class="sm:w-auto px-4 py-3.5 rounded-lg border border-neutral-300 dark:border-neutral-700 text-sm font-semibold text-neutral-800 dark:text-neutral-200 hover:bg-neutral-50 dark:hover:bg-neutral-900"
      >
        Create Card
      </button>
    </div>

    {#if !online}
      <p class="inline-flex items-center gap-1.5 text-xs text-neutral-500 dark:text-neutral-400">
        <WifiOff class="size-3.5" />
        Connect to load the starter deck. Creating cards still works offline.
      </p>
    {/if}
  </div>
{:else}
  <div class="px-4 py-6 sm:py-10 w-full max-w-xl mx-auto flex flex-col gap-7 pb-24 sm:pb-12">
    <!-- Hero counter -->
    <div class="text-center flex flex-col items-center gap-1">
      <span class="text-[11px] font-semibold uppercase tracking-[0.18em] text-neutral-500 dark:text-neutral-400">
        Cards in this run
      </span>
      <span class="text-7xl sm:text-8xl font-bold text-neutral-900 dark:text-neutral-100 tabular-nums leading-none">
        {readyCount}
      </span>
      <div class="mt-3 flex flex-wrap items-center justify-center gap-2">
        <span class="inline-flex items-center gap-1.5 rounded-full border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3 py-1 text-xs font-medium text-neutral-600 dark:text-neutral-300">
          <span class="tabular-nums font-semibold text-neutral-900 dark:text-neutral-100">{counts.due}</span>
          due now
        </span>
        <span class="inline-flex items-center gap-1.5 rounded-full border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3 py-1 text-xs font-medium text-neutral-600 dark:text-neutral-300">
          <span class="tabular-nums font-semibold text-neutral-900 dark:text-neutral-100">{counts.fresh}</span>
          new
        </span>
        <span class="inline-flex items-center gap-1.5 rounded-full border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3 py-1 text-xs font-medium text-neutral-600 dark:text-neutral-300">
          <span class="tabular-nums font-semibold text-neutral-900 dark:text-neutral-100">{counts.total}</span>
          total
        </span>
      </div>
      <div class="mt-2 inline-flex items-center gap-1.5 rounded-full bg-orange-50 dark:bg-orange-950/40 border border-orange-200/70 dark:border-orange-900/60 px-2.5 py-0.5 text-[11px] font-medium text-orange-600 dark:text-orange-400">
        <Flame class="size-3.5" />
        {activeDaysLast7}/7 day streak this week
      </div>
    </div>

    <!-- Launch controls -->
    <div class="flex flex-col gap-4 pt-6 border-t border-neutral-200 dark:border-neutral-800">
      <button
        type="button"
        disabled={readyCount === 0}
        onclick={() => startPractice(false)}
        class={`w-full inline-flex items-center justify-center gap-2 px-4 py-4 text-base font-semibold rounded-xl shadow-sm transition-colors ${
          readyCount === 0
            ? 'bg-neutral-200 text-neutral-500 cursor-not-allowed dark:bg-neutral-800 dark:text-neutral-500'
            : 'bg-green-600 text-white hover:bg-green-700 active:scale-[0.99] dark:bg-green-700 dark:hover:bg-green-600'
        }`}
      >
        <Play class="size-5 fill-current" />
        {readyCount > 0 ? 'Start Practice' : 'All caught up!'}
      </button>

      {#if readyCount === 0 && counts.total > 0}
        <button
          type="button"
          onclick={() => startPractice(true)}
          class="w-full py-2.5 text-sm font-medium rounded-lg border border-neutral-300 dark:border-neutral-700 text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900"
        >
          Practice Ahead ({Math.min(cardCount, counts.total)} cards)
        </button>
      {/if}

      <!-- Queue mode selector -->
      <div class="flex flex-wrap items-center justify-between gap-3">
        <span class="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400">
          Card mix
        </span>
        <div class="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 p-0.5 text-xs font-medium">
          {#each QUEUE_MODES as opt (opt.id)}
            <button
              type="button"
              onclick={() => (queueMode = opt.id)}
              class={`px-2.5 py-1.5 rounded-md transition-colors ${
                queueMode === opt.id
                  ? 'bg-white dark:bg-neutral-800 text-neutral-900 dark:text-white shadow-xs'
                  : 'text-neutral-500 dark:text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-200'
              }`}
            >
              {opt.label}
            </button>
          {/each}
        </div>
      </div>

      <!-- Card count selector -->
      <div class="flex items-center justify-between gap-3">
        <span class="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400">
          Number of cards
        </span>
        <div class="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 p-0.5 text-xs font-medium">
          {#each CARD_COUNTS as count (count)}
            <button
              type="button"
              onclick={() => (cardCount = count)}
              class={`px-3 py-1.5 rounded-md tabular-nums transition-colors ${
                cardCount === count
                  ? 'bg-white dark:bg-neutral-800 text-neutral-900 dark:text-white shadow-xs'
                  : 'text-neutral-500 dark:text-neutral-400 hover:text-neutral-800 dark:hover:text-neutral-200'
              }`}
            >
              {count}
            </button>
          {/each}
        </div>
      </div>

      <!-- Toggles -->
      <label class="flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 cursor-pointer">
        <input
          type="checkbox"
          bind:checked={shuffle}
          class="mt-0.5 size-4 rounded accent-green-600"
        />
        <span class="min-w-0">
          <span class="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
            Shuffle cards
          </span>
          <span class="block text-xs text-neutral-500 dark:text-neutral-400">
            Randomize card order in each run instead of going in creation order.
          </span>
        </span>
      </label>

      <label class="flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 cursor-pointer">
        <input
          type="checkbox"
          bind:checked={reverseCards}
          class="mt-0.5 size-4 rounded accent-green-600"
        />
        <span class="min-w-0">
          <span class="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
            Include reverse cards
          </span>
          <span class="block text-xs text-neutral-500 dark:text-neutral-400">
            Every second card shows the answer side first (great for two-way recall).
          </span>
        </span>
      </label>

      <label
        class={`flex items-start gap-3 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3.5 py-3 ${
          choiceAvailable ? 'cursor-pointer' : 'cursor-not-allowed opacity-60'
        }`}
      >
        <input
          type="checkbox"
          checked={choiceAvailable && multipleChoice}
          disabled={!choiceAvailable}
          onchange={(event) => (multipleChoice = event.currentTarget.checked)}
          class="mt-0.5 size-4 rounded accent-green-600 disabled:cursor-not-allowed"
        />
        <span class="min-w-0">
          <span class="block text-sm font-medium text-neutral-800 dark:text-neutral-100">
            Include multiple choice
          </span>
          <span class="block text-xs text-neutral-500 dark:text-neutral-400">
            {choiceAvailable
              ? selectedTags.length === 1
                ? 'Some cards ask you to pick from four options in this tag.'
                : 'Some cards ask you to pick from four options using this deck.'
              : 'Select a single tag to enable multiple choice.'}
          </span>
        </span>
      </label>

      <!-- Tag filter chips -->
      {#if tagSummaries.length > 0}
        <div class="pt-1">
          <div class="flex items-center justify-between mb-2">
            <span class="text-[11px] font-semibold uppercase tracking-[0.16em] text-neutral-500 dark:text-neutral-400">
              Decks / Tags
            </span>
            {#if selectedTags.length > 0}
              <button
                type="button"
                onclick={() => (selectedTags = [])}
                class="text-xs text-neutral-500 hover:text-neutral-900 dark:hover:text-neutral-200"
              >
                Clear filter
              </button>
            {/if}
          </div>
          <div class="flex flex-wrap gap-2">
            {#each tagSummaries as tag (tag.name)}
              {@const active = selectedTags.includes(tag.name)}
              {@const readyInTag = tag.due + tag.new_count}
              <button
                type="button"
                onclick={() => toggleTag(tag.name)}
                class={`inline-flex items-center gap-1.5 rounded-full px-3 py-1.5 text-xs font-medium border transition-colors ${
                  active
                    ? 'bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900 dark:border-neutral-100'
                    : 'bg-neutral-50 text-neutral-700 border-neutral-200 hover:border-neutral-400 dark:bg-neutral-900 dark:text-neutral-300 dark:border-neutral-800 dark:hover:border-neutral-600'
                }`}
              >
                <span>#{tag.name}</span>
                <span
                  class={`tabular-nums text-[11px] ${
                    active ? 'opacity-80' : 'text-neutral-400 dark:text-neutral-500'
                  }`}
                >
                  {readyInTag}/{tag.total}
                </span>
              </button>
            {/each}
          </div>
        </div>
      {/if}

      {#if readyCount === 0 && counts.total === 0}
        <p class="text-center text-xs text-neutral-500 dark:text-neutral-400">
          No cards match the selected tags. Choose another tag or clear the filter.
        </p>
      {/if}
    </div>
  </div>
{/if}
