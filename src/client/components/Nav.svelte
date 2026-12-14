<script lang="ts">
  import { CirclePlus, Layers, Library, Moon, Settings } from 'lucide-svelte';
  import SyncBadge from './SyncBadge.svelte';

  type TabId = 'practice' | 'cards' | 'settings';

  interface Props {
    activeTab: TabId;
    onTabChange: (tab: TabId) => void;
    dueCount: number;
    totalCards: number;
    online: boolean;
    syncing: boolean;
    pendingCount: number;
    lastSyncedAt: string | null;
    onSync: () => void;
    onNewCard: () => void;
  }

  let {
    activeTab,
    onTabChange,
    dueCount,
    totalCards,
    online,
    syncing,
    pendingCount,
    lastSyncedAt,
    onSync,
    onNewCard,
  }: Props = $props();

  function linkClass(active: boolean): string {
    return active
      ? 'text-sm font-semibold text-neutral-900 dark:text-neutral-100 underline underline-offset-4 decoration-2 decoration-green-500'
      : 'text-sm font-semibold text-neutral-600 dark:text-neutral-400 hover:text-neutral-900 dark:hover:text-neutral-100';
  }

  function tabClass(active: boolean): string {
    return active
      ? 'flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium text-green-600 dark:text-green-400'
      : 'flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium text-neutral-500 dark:text-neutral-400';
  }
</script>

<header
  class="safe-top sticky top-0 z-30 border-b border-neutral-200 bg-white/90 backdrop-blur dark:border-neutral-800 dark:bg-neutral-950/90"
>
  <div class="mx-auto flex h-14 max-w-5xl items-center justify-between gap-3 px-4">
    <button
      type="button"
      onclick={() => onTabChange('practice')}
      class="flex shrink-0 items-center gap-2"
    >
      <span
        class="grid size-7 place-items-center rounded-lg bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900"
      >
        <Moon class="size-4 fill-current" />
      </span>
      <span class="text-base font-bold tracking-tight text-neutral-900 dark:text-neutral-100">
        Moon Cards
      </span>
    </button>

    <nav class="hidden items-center gap-6 sm:flex" aria-label="Main navigation">
      <button
        type="button"
        onclick={() => onTabChange('practice')}
        aria-current={activeTab === 'practice' ? 'page' : undefined}
        class="inline-flex items-center gap-1.5 {linkClass(activeTab === 'practice')}"
      >
        Practice
        {#if dueCount > 0}
          <span
            class="rounded-full bg-green-100 px-1.5 py-0.5 text-[10px] font-bold tabular-nums text-green-800 dark:bg-green-950 dark:text-green-300"
          >
            {dueCount}
          </span>
        {/if}
      </button>
      <button
        type="button"
        onclick={() => onTabChange('cards')}
        aria-current={activeTab === 'cards' ? 'page' : undefined}
        class="inline-flex items-center gap-1.5 {linkClass(activeTab === 'cards')}"
      >
        Cards
        <span class="text-[11px] font-medium tabular-nums text-neutral-400 dark:text-neutral-500">
          {totalCards}
        </span>
      </button>
      <button
        type="button"
        onclick={() => onTabChange('settings')}
        aria-current={activeTab === 'settings' ? 'page' : undefined}
        class={linkClass(activeTab === 'settings')}
      >
        Settings
      </button>
    </nav>

    <div class="flex items-center gap-2">
      <SyncBadge {online} {syncing} {pendingCount} {lastSyncedAt} {onSync} />
      <button
        type="button"
        onclick={onNewCard}
        class="hidden items-center gap-1.5 rounded-md bg-neutral-900 px-3 py-1.5 text-xs font-semibold text-white hover:opacity-90 dark:bg-neutral-100 dark:text-neutral-900 sm:inline-flex"
      >
        <CirclePlus class="size-3.5" />
        Add card
      </button>
    </div>
  </div>
</header>

<nav
  class="safe-bottom fixed inset-x-0 bottom-0 z-30 border-t border-neutral-200 bg-white/95 backdrop-blur dark:border-neutral-800 dark:bg-neutral-950/95 sm:hidden"
  aria-label="Main navigation"
>
  <div class="grid h-14 grid-cols-4">
    <button
      type="button"
      onclick={() => onTabChange('practice')}
      aria-current={activeTab === 'practice' ? 'page' : undefined}
      class={tabClass(activeTab === 'practice')}
    >
      <span class="relative">
        <Layers class="size-5" />
        {#if dueCount > 0}
          <span
            class="absolute -right-3 -top-1.5 min-w-4 rounded-full bg-green-600 px-1 text-center text-[9px] font-bold leading-4 text-white"
          >
            {dueCount > 99 ? '99+' : dueCount}
          </span>
        {/if}
      </span>
      Practice
    </button>
    <button
      type="button"
      onclick={() => onTabChange('cards')}
      aria-current={activeTab === 'cards' ? 'page' : undefined}
      class={tabClass(activeTab === 'cards')}
      title={`${totalCards} cards`}
    >
      <Library class="size-5" />
      Cards
    </button>
    <button
      type="button"
      onclick={onNewCard}
      class="flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium text-neutral-500 active:text-green-600 dark:text-neutral-400"
    >
      <CirclePlus class="size-5" />
      Add
    </button>
    <button
      type="button"
      onclick={() => onTabChange('settings')}
      aria-current={activeTab === 'settings' ? 'page' : undefined}
      class={tabClass(activeTab === 'settings')}
    >
      <Settings class="size-5" />
      Settings
    </button>
  </div>
</nav>
