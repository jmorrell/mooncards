<script module lang="ts">
  export function formatRelativeTime(iso: string | null): string {
    if (!iso) return 'Never';
    const ms = Date.parse(iso);
    if (Number.isNaN(ms)) return 'Never';
    const diffSec = Math.max(0, Math.round((Date.now() - ms) / 1000));
    if (diffSec < 10) return 'just now';
    if (diffSec < 60) return `${diffSec}s ago`;
    const mins = Math.round(diffSec / 60);
    if (mins < 60) return `${mins}m ago`;
    const hrs = Math.round(mins / 60);
    if (hrs < 24) return `${hrs}h ago`;
    return `${Math.round(hrs / 24)}d ago`;
  }
</script>

<script lang="ts">
  import { Check, Cloud, CloudOff, RefreshCw } from 'lucide-svelte';

  interface Props {
    online: boolean;
    syncing: boolean;
    pendingCount: number;
    lastSyncedAt: string | null;
    onSync: () => void;
  }

  let { online, syncing, pendingCount, lastSyncedAt, onSync }: Props = $props();

  const relative = $derived(formatRelativeTime(lastSyncedAt));

  const tone = $derived(
    !online
      ? 'bg-amber-50 text-amber-800 border-amber-200 dark:bg-amber-950/60 dark:text-amber-300 dark:border-amber-800/60'
      : pendingCount > 0
        ? 'bg-sky-50 text-sky-800 border-sky-200 dark:bg-sky-950/60 dark:text-sky-300 dark:border-sky-800/60'
        : 'bg-emerald-50 text-emerald-800 border-emerald-200 dark:bg-emerald-950/50 dark:text-emerald-300 dark:border-emerald-800/50',
  );

  const title = $derived(
    !online
      ? 'Offline mode — reviews and edits are saved locally and sync when reconnected'
      : `Last synced ${relative} — tap to sync cards for offline use`,
  );
</script>

<button
  type="button"
  onclick={onSync}
  disabled={syncing || !online}
  {title}
  class="inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-xs font-medium transition-colors disabled:opacity-90 {tone}"
>
  {#if syncing}
    <RefreshCw class="size-3.5 shrink-0 animate-spin" />
    <span class="truncate">Syncing…</span>
  {:else if !online}
    <CloudOff class="size-3.5 shrink-0" />
    <span class="truncate">
      {pendingCount > 0 ? `Offline · ${pendingCount} queued` : 'Offline'}
    </span>
  {:else if pendingCount > 0}
    <Cloud class="size-3.5 shrink-0" />
    <span class="truncate">{pendingCount} to sync</span>
  {:else}
    <Check class="size-3.5 shrink-0" />
    <span class="truncate">
      Synced<span class="hidden md:inline"> · {relative}</span>
    </span>
  {/if}
</button>
