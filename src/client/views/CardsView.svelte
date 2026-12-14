<script lang="ts">
  import {
    Check,
    CheckSquare,
    Copy,
    Flag,
    MessageSquare,
    Pencil,
    Plus,
    Search,
    Sparkles,
    Square,
    Trash2,
    X,
  } from 'lucide-svelte';
  import CardContent from '../components/CardContent.svelte';
  import { copyCardToClipboard } from '../lib/clipboard.js';
  import {
    cardBucket,
    computeTagSummaries,
    searchFilterCards,
  } from '../../shared/core.js';
  import type { Bucket, CardRecord, CardStyle } from '../../shared/core.js';

  interface Props {
    cards: CardRecord[];
    cardStyle: CardStyle;
    online: boolean;
    onNewCard: () => void;
    onEditCard: (card: CardRecord) => void;
    onToggleFlag: (card: CardRecord) => Promise<void>;
    onDeleteCards: (uuids: string[]) => Promise<void>;
    onAskCard: (card: CardRecord) => void;
  }

  let {
    cards,
    cardStyle,
    online,
    onNewCard,
    onEditCard,
    onToggleFlag,
    onDeleteCards,
    onAskCard,
  }: Props = $props();

  let query = $state('');
  let nowMs = $state(Date.now());
  let selecting = $state(false);
  let selectedUuids = $state<string[]>([]);
  let confirmingBulkDelete = $state(false);
  let deletingBulk = $state(false);
  let copiedUuid = $state<string | null>(null);
  let copyTimer: ReturnType<typeof setTimeout> | undefined;

  $effect(() => {
    const timer = setInterval(() => {
      nowMs = Date.now();
    }, 60_000);
    return () => clearInterval(timer);
  });

  $effect(() => {
    return () => {
      if (copyTimer) clearTimeout(copyTimer);
    };
  });

  const filtered = $derived(searchFilterCards(cards, query, nowMs));
  const tagSummaries = $derived(computeTagSummaries(cards, nowMs, false));
  const tokens = $derived(query.split(/\s+/).filter(Boolean));

  function hasToken(token: string): boolean {
    const lower = token.toLowerCase();
    return tokens.some((t) => t.toLowerCase() === lower);
  }

  function toggleToken(token: string): void {
    const lower = token.toLowerCase();
    const current = query.split(/\s+/).filter(Boolean);
    if (current.some((t) => t.toLowerCase() === lower)) {
      query = current.filter((t) => t.toLowerCase() !== lower).join(' ');
    } else {
      query = [...current, token].join(' ');
    }
  }

  function bucketOf(card: CardRecord): Bucket {
    return cardBucket(card, nowMs);
  }

  function enterSelectMode(): void {
    selecting = true;
    selectedUuids = [];
    confirmingBulkDelete = false;
  }

  function exitSelectMode(): void {
    selecting = false;
    selectedUuids = [];
    confirmingBulkDelete = false;
  }

  function toggleSelect(uuid: string): void {
    confirmingBulkDelete = false;
    if (selectedUuids.includes(uuid)) {
      selectedUuids = selectedUuids.filter((id) => id !== uuid);
    } else {
      selectedUuids = [...selectedUuids, uuid];
    }
  }

  function selectAllFiltered(): void {
    confirmingBulkDelete = false;
    selectedUuids = filtered.map((card) => card.uuid);
  }

  function clearSelection(): void {
    confirmingBulkDelete = false;
    selectedUuids = [];
  }

  async function handleBulkDelete(): Promise<void> {
    if (selectedUuids.length === 0 || deletingBulk) return;
    deletingBulk = true;
    try {
      await onDeleteCards([...selectedUuids]);
      exitSelectMode();
    } finally {
      deletingBulk = false;
    }
  }

  function activateCard(card: CardRecord): void {
    if (selecting) {
      toggleSelect(card.uuid);
    } else {
      onEditCard(card);
    }
  }

  function handleCardKeydown(event: KeyboardEvent, card: CardRecord): void {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      activateCard(card);
    }
  }

  async function handleCopyCard(card: CardRecord): Promise<void> {
    const ok = await copyCardToClipboard(card);
    if (!ok) return;
    copiedUuid = card.uuid;
    if (copyTimer) clearTimeout(copyTimer);
    copyTimer = setTimeout(() => {
      copiedUuid = null;
    }, 1500);
  }

  function handleToggleFlag(card: CardRecord): void {
    void onToggleFlag(card);
  }
</script>

<div class="w-full max-w-5xl mx-auto px-4 py-5 pb-24 sm:pb-12 flex flex-col gap-4">
  <div class="flex items-center justify-between gap-3">
    <div>
      <h1 class="text-lg font-semibold text-neutral-900 dark:text-neutral-100">Cards</h1>
      <p class="text-xs text-neutral-500 dark:text-neutral-400">
        {cards.length} card{cards.length === 1 ? '' : 's'} in your deck
      </p>
    </div>
    <button
      type="button"
      onclick={onNewCard}
      class="inline-flex items-center gap-1.5 rounded-lg bg-green-600 hover:bg-green-700 text-white px-3.5 py-2 text-xs font-semibold shrink-0"
    >
      <Plus size={14} />
      New Card
    </button>
  </div>

  {#if !online}
    <div class="rounded-xl border border-amber-200 dark:border-amber-900 bg-amber-50 dark:bg-amber-950/30 px-3.5 py-2 text-xs text-amber-800 dark:text-amber-300">
      You are offline. Changes are saved locally and Ask AI is unavailable until you reconnect.
    </div>
  {/if}

  <div class="flex flex-col sm:flex-row gap-2.5">
    <div class="relative flex-1">
      <Search
        size={16}
        class="text-neutral-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
      />
      <input
        type="search"
        bind:value={query}
        placeholder="Search text, #tag, is:flagged, is:due, is:new…"
        aria-label="Search cards"
        class="w-full rounded-xl border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-900 pl-9 pr-9 py-2.5 text-sm text-neutral-900 dark:text-neutral-100 focus:outline-none focus:ring-2 focus:ring-green-500/50"
      />
      {#if query.length > 0}
        <button
          type="button"
          onclick={() => (query = '')}
          aria-label="Clear search"
          class="absolute right-2.5 top-1/2 -translate-y-1/2 p-1 rounded text-neutral-400 hover:text-neutral-600 dark:hover:text-neutral-200"
        >
          <X size={14} />
        </button>
      {/if}
    </div>

    <button
      type="button"
      onclick={() => (selecting ? exitSelectMode() : enterSelectMode())}
      class="inline-flex items-center justify-center gap-1.5 rounded-lg border px-3 py-2 text-xs font-medium shrink-0 {selecting
        ? 'border-neutral-900 bg-neutral-900 text-white dark:border-neutral-100 dark:bg-neutral-100 dark:text-neutral-900'
        : 'border-neutral-200 dark:border-neutral-800 text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900'}"
    >
      <CheckSquare size={14} />
      {selecting ? 'Done' : 'Select'}
    </button>
  </div>

  {#if selecting}
    <div class="rounded-xl border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3.5 py-2.5 flex flex-wrap items-center justify-between gap-2">
      <div class="flex items-center gap-3 text-xs">
        <span class="font-semibold tabular-nums">{selectedUuids.length} selected</span>
        <button
          type="button"
          onclick={selectAllFiltered}
          class="text-neutral-600 dark:text-neutral-300 hover:underline"
        >
          Select all ({filtered.length})
        </button>
        {#if selectedUuids.length > 0}
          <button
            type="button"
            onclick={clearSelection}
            class="text-neutral-500 dark:text-neutral-400 hover:underline"
          >
            Clear
          </button>
        {/if}
      </div>

      {#if confirmingBulkDelete}
        <div class="flex items-center gap-2 text-xs">
          <span class="font-medium text-red-600 dark:text-red-400">
            Delete {selectedUuids.length} card{selectedUuids.length === 1 ? '' : 's'}?
          </span>
          <button
            type="button"
            onclick={() => (confirmingBulkDelete = false)}
            disabled={deletingBulk}
            class="rounded-lg border border-neutral-300 dark:border-neutral-700 px-2.5 py-1.5 font-medium text-neutral-700 dark:text-neutral-300 disabled:opacity-50"
          >
            Cancel
          </button>
          <button
            type="button"
            onclick={() => void handleBulkDelete()}
            disabled={deletingBulk}
            class="inline-flex items-center gap-1 rounded-lg bg-red-600 hover:bg-red-700 text-white px-2.5 py-1.5 font-semibold disabled:opacity-50"
          >
            <Trash2 size={13} />
            {deletingBulk ? 'Deleting…' : 'Confirm delete'}
          </button>
        </div>
      {:else}
        <button
          type="button"
          disabled={selectedUuids.length === 0}
          onclick={() => (confirmingBulkDelete = true)}
          class="inline-flex items-center gap-1.5 rounded-lg bg-red-600 hover:bg-red-700 text-white px-3 py-1.5 text-xs font-semibold disabled:opacity-40"
        >
          <Trash2 size={14} />
          Delete selected
        </button>
      {/if}
    </div>
  {/if}

  <div class="flex flex-wrap items-center gap-1.5">
    <span class="text-xs text-neutral-500 mr-1 tabular-nums">
      {filtered.length} of {cards.length}
    </span>
    {#each [{ token: 'is:due', label: 'Due' }, { token: 'is:new', label: 'New' }, { token: 'is:flagged', label: 'Flagged' }] as chip (chip.token)}
      <button
        type="button"
        onclick={() => toggleToken(chip.token)}
        aria-pressed={hasToken(chip.token)}
        class="rounded-full px-2.5 py-0.5 text-xs font-medium border {hasToken(chip.token)
          ? 'bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900 dark:border-neutral-100'
          : 'border-neutral-200 dark:border-neutral-800 text-neutral-600 dark:text-neutral-400 hover:border-neutral-400 dark:hover:border-neutral-600'}"
      >
        {chip.label}
      </button>
    {/each}

    {#each tagSummaries.slice(0, 12) as tag (tag.name)}
      <button
        type="button"
        onclick={() => toggleToken(`#${tag.name}`)}
        aria-pressed={hasToken(`#${tag.name}`)}
        class="rounded-full px-2.5 py-0.5 text-xs font-medium border {hasToken(`#${tag.name}`)
          ? 'bg-green-600 text-white border-green-600'
          : 'border-neutral-200 dark:border-neutral-800 text-neutral-600 dark:text-neutral-400 hover:border-neutral-400 dark:hover:border-neutral-600'}"
      >
        #{tag.name}
        <span class="opacity-65 tabular-nums">{tag.total}</span>
      </button>
    {/each}
  </div>

  {#if filtered.length === 0}
    <div class="rounded-xl border border-dashed border-neutral-300 dark:border-neutral-800 p-10 text-center text-sm text-neutral-500 dark:text-neutral-400">
      {#if cards.length === 0}
        No cards yet. Create your first card or load the starter deck in Settings.
      {:else}
        No matching cards.
      {/if}
    </div>
  {:else}
    <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3.5">
      {#each filtered as card (card.uuid)}
        {@const bucket = bucketOf(card)}
        {@const isSelected = selectedUuids.includes(card.uuid)}
        <article
          class="group rounded-xl border p-4 flex flex-col gap-3 transition-colors {isSelected
            ? 'border-red-500 bg-red-50/40 dark:bg-red-950/20'
            : 'border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 hover:border-neutral-400 dark:hover:border-neutral-600'}"
        >
          <div class="flex items-start justify-between gap-2">
            {#if selecting}
              <span class="mt-0.5 shrink-0 text-neutral-500">
                {#if isSelected}
                  <CheckSquare size={16} class="text-red-600" />
                {:else}
                  <Square size={16} />
                {/if}
              </span>
            {/if}

            <div
              role="button"
              tabindex="0"
              onclick={() => activateCard(card)}
              onkeydown={(event) => handleCardKeydown(event, card)}
              class="min-w-0 flex-1 cursor-pointer text-left focus:outline-none"
            >
              <CardContent
                content={card.front}
                style={cardStyle}
                class="text-base font-medium text-neutral-900 dark:text-neutral-100 line-clamp-3"
              />
            </div>

            {#if !selecting}
              <div class="flex items-center gap-0.5 shrink-0">
                <button
                  type="button"
                  onclick={() => onAskCard(card)}
                  disabled={!online}
                  title={online ? 'Ask AI about this card' : 'Ask AI unavailable offline'}
                  aria-label="Ask AI about this card"
                  class="p-1 rounded text-violet-500 hover:text-violet-700 dark:hover:text-violet-300 disabled:opacity-30 disabled:cursor-not-allowed"
                >
                  <Sparkles size={14} />
                </button>
                <button
                  type="button"
                  onclick={() => void handleCopyCard(card)}
                  title="Copy card for LLM"
                  aria-label="Copy card"
                  class="p-1 rounded {copiedUuid === card.uuid
                    ? 'text-green-600 dark:text-green-400'
                    : 'text-neutral-300 dark:text-neutral-700 hover:text-neutral-600 dark:hover:text-neutral-300'}"
                >
                  {#if copiedUuid === card.uuid}
                    <Check size={14} />
                  {:else}
                    <Copy size={14} />
                  {/if}
                </button>
                <button
                  type="button"
                  onclick={() => handleToggleFlag(card)}
                  title={card.flagged ? 'Unflag' : 'Flag'}
                  aria-label={card.flagged ? 'Unflag card' : 'Flag card'}
                  class="p-1 rounded {card.flagged
                    ? 'text-orange-500'
                    : 'text-neutral-300 dark:text-neutral-700 hover:text-neutral-500'}"
                >
                  <Flag size={14} class={card.flagged ? 'fill-current' : ''} />
                </button>
                <button
                  type="button"
                  onclick={() => onEditCard(card)}
                  title="Edit card"
                  aria-label="Edit card"
                  class="p-1 rounded text-neutral-300 dark:text-neutral-700 hover:text-neutral-600 dark:hover:text-neutral-300"
                >
                  <Pencil size={14} />
                </button>
              </div>
            {/if}
          </div>

          <div
            role="button"
            tabindex="0"
            onclick={() => activateCard(card)}
            onkeydown={(event) => handleCardKeydown(event, card)}
            class="border-t border-neutral-100 dark:border-neutral-800 pt-2.5 flex-1 cursor-pointer text-left focus:outline-none"
          >
            <CardContent
              content={card.back}
              style={cardStyle}
              class="text-sm text-neutral-600 dark:text-neutral-400 line-clamp-4"
            />
          </div>

          <div class="flex items-center justify-between gap-2 pt-1">
            <div class="flex flex-wrap items-center gap-1 min-w-0">
              {#each card.tags as tag (tag)}
                <span class="text-[11px] px-1.5 py-0.5 rounded bg-neutral-100 dark:bg-neutral-800 text-neutral-600 dark:text-neutral-400">
                  #{tag}
                </span>
              {/each}
              {#if card.context}
                <span
                  title={card.context}
                  class="inline-flex items-center gap-0.5 text-[10px] text-violet-600 dark:text-violet-400"
                >
                  <MessageSquare size={11} />
                  AI context
                </span>
              {/if}
            </div>
            <span
              class="shrink-0 text-[10px] font-semibold uppercase tracking-wider px-1.5 py-0.5 rounded {bucket ===
              'due'
                ? 'bg-amber-100 text-amber-800 dark:bg-amber-950 dark:text-amber-300'
                : bucket === 'new'
                  ? 'bg-sky-100 text-sky-800 dark:bg-sky-950 dark:text-sky-300'
                  : 'bg-neutral-100 text-neutral-500 dark:bg-neutral-800 dark:text-neutral-400'}"
            >
              {bucket}
            </span>
          </div>
        </article>
      {/each}
    </div>
  {/if}
</div>
