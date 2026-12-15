<script lang="ts">
  import {
    ArrowUp,
    BookOpen,
    Check,
    CloudOff,
    ExternalLink,
    Globe,
    LoaderCircle,
    MessagesSquare,
    Pencil,
    Plus,
    Sparkles,
    Trash2,
    X,
  } from 'lucide-svelte';
  import type {
    CardRecord,
    ChatAction,
    ChatMessage,
    ChatRole,
    ChatSource,
  } from '../../shared/core.js';
  import { api, ApiError } from '../lib/api.js';
  import CardContent from './CardContent.svelte';

  interface Props {
    card: CardRecord;
    online: boolean;
    ensureChatReady?: () => Promise<string | null>;
    onClose: () => void;
    onMutated: () => Promise<void>;
  }

  let { card, online, ensureChatReady, onClose, onMutated }: Props = $props();

  interface RawChatResponse {
    reply?: string;
    text?: string;
    sources?: ChatSource[];
    actions?: ChatAction[];
    mutated?: boolean;
  }

  interface Turn {
    id: string;
    role: ChatRole;
    content: string;
    sources: ChatSource[];
    actions: ChatAction[];
  }

  type ActionKind = 'create_card' | 'update_card' | 'delete_card';

  const suggestions = [
    { icon: BookOpen, text: 'Explain nuance & usage' },
    { icon: MessagesSquare, text: 'Give 2 example sentences' },
    { icon: Globe, text: 'Check regional usage online' },
    { icon: Pencil, text: 'Improve this card' },
  ];

  let turns = $state<Turn[]>([]);
  let draft = $state('');
  let pending = $state(false);
  let error = $state('');
  let deleted = $state(false);
  let transcriptEl = $state<HTMLDivElement | undefined>();

  let pendingLabel = $derived(
    turns.length > 0 && turns[turns.length - 1].role === 'assistant'
      ? 'Syncing cards…'
      : 'Thinking…',
  );

  function newId(): string {
    return typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID()
      : `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  }

  function actionArguments(action: ChatAction): Record<string, unknown> {
    if (action.arguments && typeof action.arguments === 'object') {
      return action.arguments;
    }
    if (typeof action.arguments_json === 'string') {
      try {
        const parsed: unknown = JSON.parse(action.arguments_json);
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
          return parsed as Record<string, unknown>;
        }
      } catch {
        // Ignore malformed tool arguments.
      }
    }
    return {};
  }

  function actionKind(action: ChatAction): ActionKind | null {
    const candidates: unknown[] = [action.type, action.name, actionArguments(action).name];
    for (const value of candidates) {
      if (value === 'create_card' || value === 'update_card' || value === 'delete_card') {
        return value;
      }
    }
    return null;
  }

  function actionCardFront(action: ChatAction): string | null {
    const cardValue = action.card;
    if (
      cardValue &&
      typeof cardValue === 'object' &&
      'front' in cardValue &&
      typeof cardValue.front === 'string'
    ) {
      return cardValue.front;
    }
    const args = actionArguments(action);
    if (typeof args.front === 'string') return args.front;
    return null;
  }

  function actionUuid(action: ChatAction): string | undefined {
    if (typeof action.uuid === 'string') return action.uuid;
    if (typeof action.card_uuid === 'string') return action.card_uuid;
    const args = actionArguments(action);
    if (typeof args.uuid === 'string') return args.uuid;
    if (typeof args.card_uuid === 'string') return args.card_uuid;
    return undefined;
  }

  function isDeleteOf(action: ChatAction, uuid: string): boolean {
    if (actionKind(action) !== 'delete_card') return false;
    return actionUuid(action) === uuid;
  }

  function badgeSummary(action: ChatAction, current: CardRecord): string {
    const kind = actionKind(action);
    if (typeof action.summary === 'string' && action.summary.trim()) {
      return action.summary.trim();
    }
    if (kind === 'delete_card') {
      return actionUuid(action) === current.uuid ? `Deleted “${current.front}”` : 'Deleted card';
    }
    const front = actionCardFront(action);
    if (kind === 'create_card') {
      return front ? `Created “${front}”` : 'Created card';
    }
    if (kind === 'update_card') {
      return front ? `Updated “${front}”` : 'Updated card';
    }
    return '';
  }

  function isHttpUrl(value: string): boolean {
    try {
      const url = new URL(value);
      return url.protocol === 'http:' || url.protocol === 'https:';
    } catch {
      return false;
    }
  }

  function clear(): void {
    turns = [];
    draft = '';
    error = '';
  }

  function handleWindowKeydown(event: KeyboardEvent): void {
    if (event.key === 'Escape') {
      event.preventDefault();
      onClose();
    }
  }

  $effect(() => {
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = previousOverflow;
    };
  });

  $effect(() => {
    const scrollKey = `${turns.length}:${pending ? 1 : 0}:${error}`;
    if (scrollKey && transcriptEl) {
      transcriptEl.scrollTop = transcriptEl.scrollHeight;
    }
  });

  async function ask(value: string): Promise<void> {
    const content = value.trim();
    if (!online || pending || deleted || !content) return;
    if (ensureChatReady) {
      const blocked = await ensureChatReady();
      if (blocked) {
        error = blocked;
        return;
      }
      if (!online || pending || deleted || !content) return;
    }

    const previousTurns = turns;
    const userTurn: Turn = {
      id: newId(),
      role: 'user',
      content,
      sources: [],
      actions: [],
    };
    const nextTurns = [...turns, userTurn];
    turns = nextTurns;
    draft = '';
    error = '';
    pending = true;

    const { uuid, front, back, tags, context } = card;
    const messages: ChatMessage[] = nextTurns
      .slice(-23)
      .map(({ role, content: messageContent }) => ({
        role,
        content: messageContent,
      }));

    try {
      const result = await api.chat({
        card_uuid: uuid,
        card_snapshot: { front, back, tags, context },
        messages,
      });
      const response = result as unknown as RawChatResponse;
      const replyText = response.reply ?? response.text ?? '';
      const actions = response.actions ?? [];
      const sources = response.sources ?? [];
      const reply =
        replyText || (actions.length > 0 ? 'The changes below were saved.' : '');
      const assistantTurn: Turn = {
        id: newId(),
        role: 'assistant',
        content: reply,
        sources,
        actions,
      };
      turns = [...nextTurns, assistantTurn];

      const mutated =
        response.mutated === true || (response.mutated === undefined && actions.length > 0);
      if (mutated) {
        if (actions.some((action) => isDeleteOf(action, uuid))) {
          deleted = true;
        }
        try {
          await onMutated();
        } catch (err) {
          error =
            err instanceof Error && err.message
              ? `Card changes saved, but sync failed. ${err.message}`
              : 'Card changes saved. Sync again to refresh your deck.';
        }
      }
    } catch (err) {
      turns = previousTurns;
      if (!draft.trim()) draft = content;
      error =
        err instanceof ApiError
          ? err.message
          : 'Couldn’t reach AI. Check your connection and try again.';
    } finally {
      pending = false;
    }
  }

  function handleComposerKeydown(event: KeyboardEvent): void {
    if (
      event.key === 'Enter' &&
      !event.shiftKey &&
      !event.isComposing &&
      window.matchMedia('(pointer: fine)').matches
    ) {
      event.preventDefault();
      void ask(draft);
    }
  }
</script>

<svelte:window onkeydown={handleWindowKeydown} />

<div class="fixed inset-0 z-50 flex items-end bg-black/45 backdrop-blur-[2px] sm:items-stretch sm:justify-end">
  <button
    type="button"
    aria-label="Close chat"
    class="absolute inset-0"
    onclick={onClose}
  ></button>

  <div
    role="dialog"
    aria-modal="true"
    aria-labelledby="card-chat-title"
    class="safe-bottom relative flex h-[88dvh] max-h-[44rem] w-full max-w-xl flex-col overflow-hidden rounded-t-3xl bg-white shadow-2xl dark:bg-neutral-900 sm:h-full sm:max-h-none sm:rounded-none sm:border-l sm:border-neutral-200 sm:dark:border-neutral-800"
  >
    <header
      class="flex shrink-0 items-center gap-3 border-b border-neutral-200 px-4 py-3 dark:border-neutral-800"
    >
      <div
        class="grid size-10 shrink-0 place-items-center rounded-2xl bg-green-50 text-green-700 dark:bg-green-950 dark:text-green-400"
      >
        <Sparkles class="size-5" />
      </div>
      <div class="min-w-0 flex-1">
        <h2 id="card-chat-title" class="font-semibold text-neutral-900 dark:text-neutral-100">
          Ask AI
        </h2>
        <p class="truncate text-sm text-neutral-500 dark:text-neutral-400">{card.front}</p>
      </div>
      <button
        type="button"
        disabled={pending || !(turns.length > 0 || draft.length > 0 || error.length > 0)}
        onclick={clear}
        class="py-2 text-sm font-medium text-neutral-600 disabled:opacity-40 dark:text-neutral-300"
      >
        Clear
      </button>
      <button
        type="button"
        aria-label="Close chat"
        onclick={onClose}
        class="rounded-full p-2 hover:bg-neutral-100 dark:hover:bg-neutral-800"
      >
        <X class="size-5" />
      </button>
    </header>

    <div
      bind:this={transcriptEl}
      role="log"
      aria-live="polite"
      class="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain px-5 py-5"
    >
      {#if turns.length === 0 && !deleted}
        <div class="my-auto">
          <h3 class="mb-2 text-xl font-semibold tracking-tight text-neutral-900 dark:text-neutral-100">
            What would you like to know?
          </h3>
          <p class="mb-5 text-sm leading-relaxed text-neutral-500 dark:text-neutral-400">
            Ask about either side of the card, look up a source, or request a change.
          </p>
          <div class="flex flex-wrap gap-2">
            {#each suggestions as { icon: Icon, text } (text)}
              <button
                type="button"
                disabled={!online}
                onclick={() => {
                  void ask(text);
                }}
                class="inline-flex items-center gap-2 rounded-full border border-neutral-200 px-3.5 py-2.5 text-left text-sm font-medium hover:bg-green-50 disabled:opacity-50 dark:border-neutral-700 dark:hover:bg-green-950"
              >
                <Icon class="size-4 shrink-0 text-green-700 dark:text-green-400" />
                {text}
              </button>
            {/each}
          </div>
        </div>
      {/if}

      {#each turns as turn (turn.id)}
        {#if turn.role === 'user'}
          <div
            class="max-w-[88%] self-end whitespace-pre-wrap rounded-2xl rounded-br-sm bg-neutral-100 px-4 py-2.5 text-[15px] [overflow-wrap:anywhere] dark:bg-neutral-800"
          >
            {turn.content}
          </div>
        {:else}
          <div class="flex min-w-0 shrink-0 flex-col items-start gap-2.5">
            <CardContent
              content={turn.content}
              class="max-w-full overflow-x-auto text-[15px] leading-relaxed [overflow-wrap:anywhere] [&_a]:text-green-700 dark:[&_a]:text-green-400 [&_a]:underline"
            />

            {#if turn.sources.length > 0}
              <div class="flex w-full flex-wrap gap-1.5" aria-label="Web sources">
                {#each turn.sources as source, index (index)}
                  {#if isHttpUrl(source.url)}
                    <a
                      href={source.url}
                      target="_blank"
                      rel="noopener noreferrer"
                      title={source.url}
                      class="inline-flex max-w-full items-center gap-1.5 rounded-full border border-neutral-200 px-2.5 py-1.5 text-xs text-neutral-600 hover:bg-neutral-50 dark:border-neutral-700 dark:text-neutral-300 dark:hover:bg-neutral-800"
                    >
                      <Globe class="size-3.5 shrink-0" />
                      <span class="truncate">{source.title}</span>
                      <ExternalLink class="size-3 shrink-0" />
                    </a>
                  {/if}
                {/each}
              </div>
            {/if}

            {#if turn.actions.length > 0}
              <div class="flex flex-wrap gap-1.5">
                {#each turn.actions as action, index (index)}
                  {@const kind = actionKind(action)}
                  {#if kind === 'create_card'}
                    <span
                      class="inline-flex max-w-full items-center gap-1.5 rounded-md bg-green-100 px-2 py-1.5 text-xs font-medium text-green-800 dark:bg-green-950 dark:text-green-300"
                    >
                      <Plus class="size-3.5 shrink-0" />
                      <span class="truncate">{badgeSummary(action, card)}</span>
                    </span>
                  {:else if kind === 'update_card'}
                    <span
                      class="inline-flex max-w-full items-center gap-1.5 rounded-md bg-amber-100 px-2 py-1.5 text-xs font-medium text-amber-900 dark:bg-amber-950 dark:text-amber-300"
                    >
                      <Check class="size-3.5 shrink-0" />
                      <span class="truncate">{badgeSummary(action, card)}</span>
                    </span>
                  {:else if kind === 'delete_card'}
                    <span
                      class="inline-flex max-w-full items-center gap-1.5 rounded-md bg-red-100 px-2 py-1.5 text-xs font-medium text-red-800 dark:bg-red-950 dark:text-red-300"
                    >
                      <Trash2 class="size-3.5 shrink-0" />
                      <span class="truncate">{badgeSummary(action, card)}</span>
                    </span>
                  {/if}
                {/each}
              </div>
            {/if}
          </div>
        {/if}
      {/each}

      {#if pending}
        <div class="inline-flex items-center gap-2 text-sm text-neutral-500 dark:text-neutral-400">
          <LoaderCircle class="size-4 animate-spin" />
          {pendingLabel}
        </div>
      {/if}

      {#if error}
        <p role="alert" class="text-sm text-red-600 dark:text-red-400">{error}</p>
      {/if}
    </div>

    <footer class="shrink-0 px-4">
      {#if deleted}
        <p role="status" class="mb-4 text-center text-sm text-neutral-500 dark:text-neutral-400">
          This card has been deleted.
        </p>
      {:else if !online}
        <p
          role="status"
          class="mb-4 flex items-center gap-2 rounded-xl bg-amber-50 p-3 text-sm text-amber-900 dark:bg-amber-950 dark:text-amber-200"
        >
          <CloudOff class="size-4 shrink-0" /> Connect to the internet to ask AI about this card
        </p>
      {:else}
        <form
          onsubmit={(event) => {
            event.preventDefault();
            void ask(draft);
          }}
          class="flex items-end gap-2 rounded-2xl border border-neutral-300 bg-neutral-50 p-1.5 focus-within:ring-2 focus-within:ring-green-500/40 dark:border-neutral-700 dark:bg-neutral-950"
        >
          <textarea
            aria-label="Ask about this card"
            placeholder="Ask about this card…"
            bind:value={draft}
            maxlength={8000}
            rows={1}
            onkeydown={handleComposerKeydown}
            class="max-h-28 min-h-10 min-w-0 flex-1 resize-none bg-transparent px-2 py-2 text-base leading-6 outline-none [field-sizing:content]"
          ></textarea>
          <button
            type="submit"
            aria-label="Send message"
            disabled={pending || !draft.trim()}
            class="grid size-10 shrink-0 place-items-center rounded-xl bg-green-700 text-white hover:bg-green-800 disabled:opacity-40 dark:bg-green-600"
          >
            <ArrowUp class="size-5" />
          </button>
        </form>
      {/if}
      <p class="py-2.5 text-center text-xs text-neutral-500 dark:text-neutral-400">
        Closing clears the chat. Card changes are saved.
      </p>
    </footer>
  </div>
</div>
