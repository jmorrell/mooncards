<script lang="ts">
  import { untrack } from 'svelte';
  import { ChevronRight, Eye, PenLine, Trash2, X } from 'lucide-svelte';
  import CardContent from './CardContent.svelte';
  import {
    normalizeContext,
    normalizeTags,
    normalizeTagsCsv,
    type CardRecord,
  } from '../../shared/core.js';

  interface CardSaveInput {
    front: string;
    back: string;
    tags: string[];
    context: string | null;
    flagged: boolean;
  }

  interface Props {
    card: CardRecord | null;
    existingTags: string[];
    onClose: () => void;
    onSave: (input: CardSaveInput) => Promise<void>;
    onDelete?: (uuid: string) => Promise<void>;
  }

  let { card, existingTags, onClose, onSave, onDelete }: Props = $props();

  let front = $state(untrack(() => card?.front ?? ''));
  let back = $state(untrack(() => card?.back ?? ''));
  let context = $state(untrack(() => card?.context ?? ''));
  let tags = $state<string[]>(untrack(() => (card?.tags ? [...card.tags] : [])));
  let tagDraft = $state('');
  let flagged = $state(untrack(() => card?.flagged ?? false));
  let notesOpen = $state(untrack(() => Boolean(card?.context?.trim())));
  let preview = $state(false);
  let saving = $state(false);
  let deleting = $state(false);
  let confirmingDelete = $state(false);
  let error = $state('');

  let suggestions = $derived.by(() => {
    const query = tagDraft.trim().toLowerCase();
    const available = existingTags.filter(
      (tag) => !tags.includes(tag) && tag.toLowerCase().includes(query),
    );
    return available.slice(0, 6);
  });

  function commitDraft(): void {
    const added = normalizeTagsCsv(tagDraft);
    if (added.length > 0) {
      tags = normalizeTags([...tags, ...added]);
    }
    tagDraft = '';
  }

  function handleTagKeydown(event: KeyboardEvent): void {
    if (event.key === 'Enter' || event.key === ',') {
      event.preventDefault();
      commitDraft();
    } else if (event.key === 'Backspace' && !tagDraft && tags.length > 0) {
      tags = tags.slice(0, -1);
    }
  }

  function addSuggestion(tag: string): void {
    tags = normalizeTags([...tags, tag]);
    tagDraft = '';
  }

  function removeTag(tag: string): void {
    tags = tags.filter((item) => item !== tag);
  }

  function handleWindowKeydown(event: KeyboardEvent): void {
    if (event.key !== 'Escape' || saving || deleting) return;
    event.preventDefault();
    if (confirmingDelete) {
      confirmingDelete = false;
    } else {
      onClose();
    }
  }

  async function handleSubmit(event: SubmitEvent): Promise<void> {
    event.preventDefault();
    const finalTags = normalizeTags([...tags, ...normalizeTagsCsv(tagDraft)]);
    const trimmedFront = front.trim();
    const trimmedBack = back.trim();
    if (!trimmedFront || !trimmedBack) {
      error = 'Both front and back are required.';
      return;
    }
    saving = true;
    error = '';
    try {
      await onSave({
        front: trimmedFront,
        back: trimmedBack,
        tags: finalTags,
        context: normalizeContext(context),
        flagged,
      });
      onClose();
    } catch (err) {
      error = err instanceof Error ? err.message : 'Could not save card';
    } finally {
      saving = false;
    }
  }

  async function handleConfirmDelete(): Promise<void> {
    if (!card || !onDelete || deleting) return;
    deleting = true;
    error = '';
    try {
      await onDelete(card.uuid);
      onClose();
    } catch (err) {
      error = err instanceof Error ? err.message : 'Could not delete card';
      confirmingDelete = false;
    } finally {
      deleting = false;
    }
  }
</script>

<svelte:window onkeydown={handleWindowKeydown} />

<div class="fixed inset-0 z-50 flex items-end justify-center p-0 sm:items-center sm:p-4">
  <button
    type="button"
    aria-label="Close modal"
    class="absolute inset-0 bg-black/50 backdrop-blur-[1px]"
    onclick={() => {
      if (!saving && !deleting) onClose();
    }}
  ></button>

  <div
    role="dialog"
    aria-modal="true"
    aria-labelledby="card-edit-title"
    class="relative flex max-h-[92svh] w-full flex-col overflow-hidden rounded-t-2xl border border-neutral-200 bg-white shadow-2xl dark:border-neutral-800 dark:bg-neutral-900 sm:max-w-xl sm:rounded-xl"
  >
    <div
      class="flex items-center justify-between border-b border-neutral-200 px-5 py-3.5 dark:border-neutral-800"
    >
      <h2 id="card-edit-title" class="text-base font-semibold text-neutral-900 dark:text-neutral-100">
        {card ? 'Edit card' : 'New card'}
      </h2>
      <div class="flex items-center gap-2">
        <button
          type="button"
          onclick={() => (preview = !preview)}
          class="inline-flex items-center gap-1 rounded-md bg-neutral-100 px-2.5 py-1.5 text-xs font-medium text-neutral-700 dark:bg-neutral-800 dark:text-neutral-300"
        >
          {#if preview}
            <PenLine class="size-3.5" />
            Edit
          {:else}
            <Eye class="size-3.5" />
            Preview
          {/if}
        </button>
        <button
          type="button"
          onclick={onClose}
          aria-label="Close"
          class="rounded-md p-1.5 text-neutral-500 hover:bg-neutral-100 dark:hover:bg-neutral-800"
        >
          <X class="size-4" />
        </button>
      </div>
    </div>

    <form onsubmit={handleSubmit} class="flex flex-col gap-4 overflow-y-auto p-5">
      {#if error}
        <div
          role="alert"
          class="rounded-md border border-red-200 bg-red-50 px-3 py-2 text-sm text-red-600 dark:border-red-900 dark:bg-red-950/40 dark:text-red-400"
        >
          {error}
        </div>
      {/if}

      {#if preview}
        <div class="flex flex-col gap-4">
          <div class="rounded-lg border border-neutral-200 p-4 dark:border-neutral-800">
            <div
              class="mb-2 text-[11px] font-semibold uppercase tracking-wider text-neutral-400"
            >
              Front
            </div>
            <CardContent content={front || '*Empty*'} style="sans" class="card-text" />
          </div>
          <div class="rounded-lg border border-neutral-200 p-4 dark:border-neutral-800">
            <div
              class="mb-2 text-[11px] font-semibold uppercase tracking-wider text-neutral-400"
            >
              Back
            </div>
            <CardContent content={back || '*Empty*'} style="sans" class="card-text" />
          </div>
        </div>
      {:else}
        <div>
          <label
            for="card-front"
            class="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400"
          >
            Front (Prompt)
          </label>
          <textarea
            id="card-front"
            bind:value={front}
            rows={3}
            placeholder="e.g. ¿Me regala un vaso de agua?"
            class="w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50 dark:border-neutral-700 dark:bg-neutral-950"
          ></textarea>
        </div>

        <div>
          <label
            for="card-back"
            class="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400"
          >
            Back (Answer)
          </label>
          <textarea
            id="card-back"
            bind:value={back}
            rows={4}
            placeholder="e.g. Could you please give me a glass of water? (Markdown supported)"
            class="w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50 dark:border-neutral-700 dark:bg-neutral-950"
          ></textarea>
        </div>

        <div>
          <label
            for="card-tags"
            class="mb-1.5 block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400"
          >
            Tags
          </label>
          <div
            class="flex flex-wrap items-center gap-1.5 rounded-lg border border-neutral-300 bg-neutral-50 px-2.5 py-2 focus-within:ring-2 focus-within:ring-green-500/50 dark:border-neutral-700 dark:bg-neutral-950"
          >
            {#each tags as tag (tag)}
              <span
                class="inline-flex items-center gap-1 rounded bg-neutral-200 px-2 py-0.5 text-xs font-medium text-neutral-800 dark:bg-neutral-800 dark:text-neutral-200"
              >
                #{tag}
                <button
                  type="button"
                  onclick={() => removeTag(tag)}
                  aria-label={`Remove ${tag}`}
                  class="text-neutral-500 hover:text-neutral-900 dark:hover:text-white"
                >
                  &times;
                </button>
              </span>
            {/each}
            <input
              id="card-tags"
              type="text"
              bind:value={tagDraft}
              onkeydown={handleTagKeydown}
              onblur={commitDraft}
              placeholder="spanish, food…"
              class="min-w-[10ch] flex-1 bg-transparent text-sm focus:outline-none"
            />
          </div>
          {#if suggestions.length > 0}
            <div class="mt-2 flex flex-wrap gap-1.5">
              {#each suggestions as suggestion (suggestion)}
                <button
                  type="button"
                  onclick={() => addSuggestion(suggestion)}
                  class="rounded-full border border-neutral-200 px-2 py-0.5 text-xs text-neutral-600 hover:bg-neutral-100 dark:border-neutral-700 dark:text-neutral-300 dark:hover:bg-neutral-800"
                >
                  + #{suggestion}
                </button>
              {/each}
            </div>
          {/if}
        </div>

        <div>
          <button
            type="button"
            onclick={() => (notesOpen = !notesOpen)}
            aria-expanded={notesOpen}
            aria-controls="card-context-panel"
            class="flex w-full items-center gap-1.5 py-1 text-sm font-medium text-neutral-700 dark:text-neutral-300"
          >
            <ChevronRight
              class="size-4 transition-transform {notesOpen ? 'rotate-90' : ''}"
            />
            Context / Notes for AI
            <span class="ml-auto text-xs font-normal text-neutral-500 dark:text-neutral-400">
              {context.trim() ? 'Notes added' : 'Optional'}
            </span>
          </button>
          {#if notesOpen}
            <textarea
              id="card-context-panel"
              aria-label="Context / Notes for AI"
              bind:value={context}
              rows={3}
              placeholder="Region, grammar, when you’d say this, or why you made this card…"
              class="mt-2 w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50 dark:border-neutral-700 dark:bg-neutral-950"
            ></textarea>
          {/if}
        </div>

        <label
          class="inline-flex cursor-pointer items-center gap-2 text-sm text-neutral-700 dark:text-neutral-300"
        >
          <input
            type="checkbox"
            bind:checked={flagged}
            class="size-4 rounded border-neutral-400 accent-orange-500"
          />
          Flag for review / LLM follow-up
        </label>
      {/if}

      <div
        class="safe-bottom flex flex-wrap items-center justify-between gap-3 border-t border-neutral-200 pt-2 dark:border-neutral-800"
      >
        {#if card && onDelete}
          {#if confirmingDelete}
            <div class="flex flex-wrap items-center gap-2">
              <span class="text-xs font-medium text-neutral-600 dark:text-neutral-300">
                Delete this card?
              </span>
              <button
                type="button"
                onclick={() => (confirmingDelete = false)}
                disabled={deleting}
                class="rounded-lg px-2.5 py-1.5 text-xs font-medium text-neutral-600 hover:bg-neutral-100 disabled:opacity-50 dark:text-neutral-300 dark:hover:bg-neutral-800"
              >
                Keep
              </button>
              <button
                type="button"
                onclick={() => {
                  void handleConfirmDelete();
                }}
                disabled={deleting}
                class="inline-flex items-center gap-1 rounded-lg bg-red-600 px-2.5 py-1.5 text-xs font-semibold text-white hover:bg-red-700 disabled:opacity-50"
              >
                <Trash2 class="size-3.5" />
                {deleting ? 'Deleting…' : 'Confirm delete'}
              </button>
            </div>
          {:else}
            <button
              type="button"
              onclick={() => (confirmingDelete = true)}
              class="inline-flex items-center gap-1.5 rounded-lg px-3 py-2 text-sm font-medium text-red-600 hover:bg-red-50 dark:text-red-400 dark:hover:bg-red-950/40"
            >
              <Trash2 class="size-4" />
              Delete
            </button>
          {/if}
        {:else}
          <div></div>
        {/if}

        <div class="flex items-center gap-2">
          <button
            type="button"
            onclick={onClose}
            class="rounded-lg px-4 py-2 text-sm font-medium text-neutral-600 hover:bg-neutral-100 dark:text-neutral-300 dark:hover:bg-neutral-800"
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={saving || deleting}
            class="rounded-lg bg-green-600 px-5 py-2 text-sm font-semibold text-white hover:bg-green-700 disabled:opacity-50"
          >
            {saving ? 'Saving…' : 'Save card'}
          </button>
        </div>
      </div>
    </form>
  </div>
</div>
