import { Layers, Library, PlusCircle, Settings, Moon, Sun } from 'lucide-react';
import { SyncBadge } from './SyncBadge.js';

export type TabId = 'practice' | 'cards' | 'settings';

interface NavProps {
  activeTab: TabId;
  onSelectTab: (tab: TabId) => void;
  onOpenNewCard: () => void;
  darkMode: boolean;
  onToggleDark: () => void;
  online: boolean;
  syncing: boolean;
  pendingCount: number;
  cardCount: number;
  lastSyncedAt: string | null;
  onSync: () => void;
}

export function Nav({
  activeTab,
  onSelectTab,
  onOpenNewCard,
  darkMode,
  onToggleDark,
  online,
  syncing,
  pendingCount,
  cardCount,
  lastSyncedAt,
  onSync,
}: NavProps) {
  const linkClass = (active: boolean) =>
    active
      ? 'text-sm font-semibold text-neutral-900 dark:text-neutral-100 underline underline-offset-4 decoration-2 decoration-green-500'
      : 'text-sm font-semibold text-neutral-600 dark:text-neutral-400 hover:text-neutral-900 dark:hover:text-neutral-100';

  return (
    <>
      {/* Top Navbar */}
      <header className="sticky top-0 z-30 border-b border-neutral-200 dark:border-neutral-800 bg-white/90 dark:bg-neutral-950/90 backdrop-blur safe-top">
        <div className="max-w-5xl mx-auto px-4 h-14 flex items-center justify-between gap-3">
          <button
            type="button"
            onClick={() => onSelectTab('practice')}
            className="flex items-center gap-2 shrink-0"
          >
            <span className="grid size-7 place-items-center rounded-lg bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900">
              <Moon className="size-4 fill-current" />
            </span>
            <span className="text-base font-bold tracking-tight text-neutral-900 dark:text-neutral-100">
              Moon Cards
            </span>
          </button>

          {/* Desktop nav links */}
          <nav className="hidden sm:flex items-center gap-6">
            <button
              type="button"
              onClick={() => onSelectTab('practice')}
              className={linkClass(activeTab === 'practice')}
            >
              Practice
            </button>
            <button
              type="button"
              onClick={() => onSelectTab('cards')}
              className={linkClass(activeTab === 'cards')}
            >
              Cards
            </button>
            <button
              type="button"
              onClick={() => onSelectTab('settings')}
              className={linkClass(activeTab === 'settings')}
            >
              Sync &amp; MCP
            </button>
          </nav>

          <div className="flex items-center gap-2">
            <SyncBadge
              online={online}
              syncing={syncing}
              pendingCount={pendingCount}
              cardCount={cardCount}
              lastSyncedAt={lastSyncedAt}
              onSync={onSync}
              compact
            />
            <button
              type="button"
              onClick={onOpenNewCard}
              className="hidden sm:inline-flex items-center gap-1.5 rounded-md bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 px-3 py-1.5 text-xs font-semibold hover:opacity-90"
            >
              <PlusCircle className="size-3.5" />
              Add card
            </button>
            <button
              type="button"
              onClick={onToggleDark}
              aria-label="Toggle dark mode"
              className="p-2 rounded-md text-neutral-500 hover:bg-neutral-100 dark:hover:bg-neutral-800"
            >
              {darkMode ? <Sun className="size-4" /> : <Moon className="size-4" />}
            </button>
          </div>
        </div>
      </header>

      {/* Mobile bottom tab bar */}
      <nav className="sm:hidden fixed bottom-0 left-0 right-0 z-30 border-t border-neutral-200 dark:border-neutral-800 bg-white/95 dark:bg-neutral-950/95 backdrop-blur safe-bottom">
        <div className="grid grid-cols-4 h-14">
          <button
            type="button"
            onClick={() => onSelectTab('practice')}
            className={`flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium ${
              activeTab === 'practice'
                ? 'text-green-600 dark:text-green-400'
                : 'text-neutral-500 dark:text-neutral-400'
            }`}
          >
            <Layers className="size-5" />
            Practice
          </button>
          <button
            type="button"
            onClick={() => onSelectTab('cards')}
            className={`flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium ${
              activeTab === 'cards'
                ? 'text-green-600 dark:text-green-400'
                : 'text-neutral-500 dark:text-neutral-400'
            }`}
          >
            <Library className="size-5" />
            Cards
          </button>
          <button
            type="button"
            onClick={onOpenNewCard}
            className="flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium text-neutral-500 dark:text-neutral-400 active:text-green-600"
          >
            <PlusCircle className="size-5" />
            Add
          </button>
          <button
            type="button"
            onClick={() => onSelectTab('settings')}
            className={`flex flex-col items-center justify-center gap-0.5 text-[11px] font-medium ${
              activeTab === 'settings'
                ? 'text-green-600 dark:text-green-400'
                : 'text-neutral-500 dark:text-neutral-400'
            }`}
          >
            <Settings className="size-5" />
            Sync/MCP
          </button>
        </div>
      </nav>
    </>
  );
}
