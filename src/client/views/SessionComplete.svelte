<script lang="ts">
  import { ArrowLeft, CircleCheck, RotateCcw } from 'lucide-svelte';
  import type { StudySession } from '../../shared/core.js';

  interface Props {
    session: StudySession;
    onBackHome: () => void;
    onPracticeAgain: () => void;
  }

  let { session, onBackHome, onPracticeAgain }: Props = $props();

  const completedCount = $derived(session.hard_count + session.good_count + session.easy_count);

  const breakdown: { label: string; count: number; colorClass: string }[] = $derived([
    { label: 'Again', count: session.again_count, colorClass: 'text-red-500' },
    { label: 'Hard', count: session.hard_count, colorClass: 'text-orange-500' },
    { label: 'Good', count: session.good_count, colorClass: 'text-amber-500' },
    {
      label: 'Easy',
      count: session.easy_count,
      colorClass: 'text-green-600 dark:text-green-400',
    },
  ]);
</script>

<div class="px-4 py-12 flex items-center justify-center">
  <div class="w-full max-w-md rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-7 text-center shadow-sm">
    <div class="mx-auto mb-3 size-14 rounded-full bg-green-50 dark:bg-green-950/50 flex items-center justify-center text-green-500">
      <CircleCheck class="size-10" />
    </div>
    <h2 class="text-2xl font-bold text-neutral-900 dark:text-neutral-100">Session Complete</h2>
    <p class="mt-1 text-sm text-neutral-500 dark:text-neutral-400 mb-6">
      Nice work — your progress has been saved.
    </p>

    <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-4 mb-6">
      <div class="pb-4 border-b border-neutral-200 dark:border-neutral-700">
        <div class="text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
          Cards completed
        </div>
        <div class="text-3xl font-bold tabular-nums mt-1 text-neutral-900 dark:text-neutral-100">
          {completedCount}
        </div>
      </div>

      <div class="grid grid-cols-4 gap-2 pt-3">
        {#each breakdown as item (item.label)}
          <div>
            <div class={`text-lg font-bold tabular-nums ${item.colorClass}`}>{item.count}</div>
            <div class="text-[11px] text-neutral-500 dark:text-neutral-400">{item.label}</div>
          </div>
        {/each}
      </div>
    </div>

    <div class="flex flex-col gap-2.5">
      <button
        type="button"
        onclick={onPracticeAgain}
        class="w-full inline-flex items-center justify-center gap-2 py-3 rounded-xl bg-green-600 hover:bg-green-700 text-white text-sm font-semibold transition-colors"
      >
        <RotateCcw class="size-4" />
        Practice Again
      </button>
      <button
        type="button"
        onclick={onBackHome}
        class="w-full inline-flex items-center justify-center gap-2 py-3 rounded-xl border border-neutral-300 dark:border-neutral-700 text-neutral-800 dark:text-neutral-200 text-sm font-semibold hover:bg-neutral-50 dark:hover:bg-neutral-900 transition-colors"
      >
        <ArrowLeft class="size-4" />
        Back to Practice
      </button>
    </div>
  </div>
</div>
