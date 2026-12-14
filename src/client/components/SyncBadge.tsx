import { Cloud, CloudOff, RefreshCw, Check } from 'lucide-react';

interface SyncBadgeProps {
  online: boolean;
  syncing: boolean;
  pendingCount: number;
  cardCount: number;
  lastSyncedAt: string | null;
  onSync: () => void;
  compact?: boolean;
}

export function formatRelativeTime(iso: string | null): string {
  if (!iso) return 'Never';
  const diffSec = Math.max(0, Math.round((Date.now() - Date.parse(iso)) / 1000));
  if (diffSec < 10) return 'just now';
  if (diffSec < 60) return `${diffSec}s ago`;
  const mins = Math.round(diffSec / 60);
  if (mins < 60) return `${mins}m ago`;
  const hrs = Math.round(mins / 60);
  if (hrs < 24) return `${hrs}h ago`;
  return `${Math.round(hrs / 24)}d ago`;
}

export function SyncBadge({
  online,
  syncing,
  pendingCount,
  cardCount,
  lastSyncedAt,
  onSync,
  compact = false,
}: SyncBadgeProps) {
  const isOffline = !online;

  const badgeTone = isOffline
    ? 'bg-amber-50 text-amber-800 border-amber-200 dark:bg-amber-950/60 dark:text-amber-300 dark:border-amber-800/60'
    : pendingCount > 0
      ? 'bg-sky-50 text-sky-800 border-sky-200 dark:bg-sky-950/60 dark:text-sky-300 dark:border-sky-800/60'
      : 'bg-emerald-50 text-emerald-800 border-emerald-200 dark:bg-emerald-950/50 dark:text-emerald-300 dark:border-emerald-800/50';

  const label = syncing
    ? 'Syncing…'
    : isOffline
      ? pendingCount > 0
        ? `Offline · ${pendingCount} queued`
        : `Offline · ${cardCount} cached`
      : pendingCount > 0
        ? `${pendingCount} to sync`
        : compact
          ? 'Synced'
          : `Offline ready · ${cardCount} cards · ${formatRelativeTime(lastSyncedAt)}`;

  return (
    <button
      type="button"
      onClick={onSync}
      disabled={syncing || isOffline}
      title={
        isOffline
          ? 'Offline mode — reviews and edits are saved locally and sync when reconnected'
          : 'Tap to sync cards for offline use'
      }
      className={`inline-flex items-center gap-1.5 rounded-full border px-2.5 py-1 text-xs font-medium transition-colors disabled:opacity-90 ${badgeTone}`}
    >
      {syncing ? (
        <RefreshCw className="size-3.5 animate-spin shrink-0" />
      ) : isOffline ? (
        <CloudOff className="size-3.5 shrink-0" />
      ) : pendingCount > 0 ? (
        <Cloud className="size-3.5 shrink-0" />
      ) : (
        <Check className="size-3.5 shrink-0" />
      )}
      <span className="truncate">{label}</span>
    </button>
  );
}
