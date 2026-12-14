import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  practiceBuildSession,
  type CardRecord,
  type CardStyle,
  type DailyActivity,
  type PracticeConfig,
  type RatingName,
  type ReviewMode,
  type StudySession,
  type UserProfile,
} from '../shared/core.js';
import { api, ApiError } from './lib/api.js';
import { clearAllLocalData } from './lib/db.js';
import {
  createCardOfflineFirst,
  deleteCardOfflineFirst,
  loadLocalSnapshot,
  rateCardOfflineFirst,
  syncWithServer,
  updateCardOfflineFirst,
  type LocalSnapshot,
} from './lib/sync.js';
import { Nav, type TabId } from './components/Nav.js';
import { CardEditModal, type CardFields } from './components/CardEditModal.js';
import { CardChatSheet } from './components/CardChatSheet.js';
import { AuthView } from './views/AuthView.js';
import { PracticeHome, type PracticeLaunchConfig } from './views/PracticeHome.js';
import { PracticeSession, type SessionStatsResult } from './views/PracticeSession.js';
import { SessionComplete } from './views/SessionComplete.js';
import { CardsView } from './views/CardsView.js';
import { SettingsView } from './views/SettingsView.js';

type SnapshotWithAuth = LocalSnapshot & { authenticated?: boolean };

interface ActiveSessionState {
  session: StudySession;
  poolUuids: Set<string>;
  deckName: string;
}

export function App() {
  const [booting, setBooting] = useState(true);
  const [initialized, setInitialized] = useState(true);
  const [authenticated, setAuthenticated] = useState(false);
  const [user, setUser] = useState<UserProfile | null>(null);

  const [cards, setCards] = useState<CardRecord[]>([]);
  const [activity, setActivity] = useState<DailyActivity[]>([]);
  const [lastSyncedAt, setLastSyncedAt] = useState<string | null>(null);
  const [pendingCount, setPendingCount] = useState(0);

  const [online, setOnline] = useState<boolean>(() =>
    typeof navigator !== 'undefined' ? navigator.onLine : true,
  );
  const [syncing, setSyncing] = useState(false);

  const [activeTab, setActiveTab] = useState<TabId>('practice');
  const [activeSession, setActiveSession] = useState<ActiveSessionState | null>(null);
  const [completedStats, setCompletedStats] = useState<SessionStatsResult | null>(null);

  const [modalOpen, setModalOpen] = useState(false);
  const [editingCard, setEditingCard] = useState<CardRecord | null>(null);
  const [chatCard, setChatCard] = useState<CardRecord | null>(null);
  const tagPool = useMemo(
    () =>
      activeSession
        ? cards.filter((card) => activeSession.poolUuids.has(card.uuid))
        : [],
    [activeSession, cards],
  );

  const [darkMode, setDarkMode] = useState<boolean>(() =>
    document.documentElement.classList.contains('dark'),
  );

  // Keep DOM dark class + mobile status bar theme-color in sync
  useEffect(() => {
    document.documentElement.classList.toggle('dark', darkMode);
    try {
      localStorage.setItem('darkMode', String(darkMode));
    } catch {}
    const meta = document.getElementById('theme-color-meta');
    if (meta) meta.setAttribute('content', darkMode ? '#0a0a0a' : '#ffffff');
  }, [darkMode]);

  const applyLocalSnapshot = useCallback((snap: LocalSnapshot) => {
    setCards(snap.cards);
    setActivity(snap.activity);
    if (snap.user) setUser(snap.user);
    setLastSyncedAt(snap.lastSyncedAt);
    setPendingCount(snap.pendingCount);
  }, []);

  const applySnapshot = useCallback(async (): Promise<SnapshotWithAuth> => {
    const raw: unknown = await loadLocalSnapshot();
    const snap = raw as SnapshotWithAuth;
    applyLocalSnapshot(snap);
    return snap;
  }, [applyLocalSnapshot]);

  const runSync = useCallback(
    async (fresh = false) => {
      if (typeof navigator !== 'undefined' && !navigator.onLine) return false;
      setSyncing(true);
      try {
        const raw: unknown = await syncWithServer(fresh);
        const snap = raw as SnapshotWithAuth;
        applyLocalSnapshot(snap);
        return true;
      } catch (err) {
        if (err instanceof ApiError && err.status === 401) {
          setAuthenticated(false);
        }
        return false;
      } finally {
        setSyncing(false);
      }
    },
    [applyLocalSnapshot],
  );

  const handleCardsMutated = async () => {
    if (await runSync(true)) return;
    // The write already succeeded on the Worker. If the network dropped before
    // sync, refresh whatever is available locally.
    await applySnapshot();
  };

  // Boot: load IndexedDB immediately (airplane-mode friendly!) then verify/sync if online
  useEffect(() => {
    let cancelled = false;
    (async () => {
      let snap: SnapshotWithAuth;
      try {
        snap = await applySnapshot();
      } catch {
        snap = {
          cards: [],
          activity: [],
          user: null,
          lastSyncedAt: null,
          pendingCount: 0,
          authenticated: false,
        };
      }
      const cachedAuth = snap.authenticated ?? Boolean(snap.user);

      if (cachedAuth && typeof navigator !== 'undefined' && !navigator.onLine) {
        if (!cancelled) {
          setAuthenticated(true);
          setBooting(false);
        }
        return;
      }

      try {
        const status = await api.authStatus();
        if (cancelled) return;
        setInitialized(status.initialized);
        setAuthenticated(status.authenticated);
        if (status.user) {
          setUser(status.user);
        }
        setBooting(false);

        if (status.authenticated) {
          runSync();
        }
      } catch {
        // Network unreachable (e.g., plane Wi-Fi captive portal or offline)
        if (!cancelled) {
          if (cachedAuth) {
            setAuthenticated(true);
          }
          setBooting(false);
        }
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [applySnapshot, runSync]);

  // Listen to online/offline & foreground resume to flush queued offline reviews
  useEffect(() => {
    const handleOnline = () => {
      setOnline(true);
      if (authenticated) runSync();
    };
    const handleOffline = () => setOnline(false);
    const handleVisibility = () => {
      if (document.visibilityState === 'visible' && navigator.onLine && authenticated) {
        runSync();
      }
    };
    window.addEventListener('online', handleOnline);
    window.addEventListener('offline', handleOffline);
    document.addEventListener('visibilitychange', handleVisibility);
    return () => {
      window.removeEventListener('online', handleOnline);
      window.removeEventListener('offline', handleOffline);
      document.removeEventListener('visibilitychange', handleVisibility);
    };
  }, [authenticated, runSync]);

  const allTags = useMemo(() => {
    const set = new Set<string>();
    for (const c of cards) {
      for (const t of c.tags) set.add(t);
    }
    return [...set].sort();
  }, [cards]);

  const handleStartSession = (config: PracticeLaunchConfig) => {
    const coreConfig: PracticeConfig = {
      selected_tags: config.selectedTags,
      card_count: config.cardCount,
      reverse_cards: config.reverseCards,
      multiple_choice: config.multipleChoice,
      shuffle: config.shuffle,
      queue_mode: config.queueMode,
    };
    const nowMs = Date.now();
    const seed = Math.floor(Math.random() * 2_000_000_000) + 1;
    const session = practiceBuildSession(
      cards,
      coreConfig,
      nowMs,
      Boolean(config.includeScheduledFallback),
      seed,
    );
    if (session.items.length === 0) return;

    const pool =
      config.selectedTags.length === 0
        ? cards
        : cards.filter((c) => c.tags.some((t) => config.selectedTags.includes(t)));
    const deckName =
      config.selectedTags.length === 0
        ? 'All Cards'
        : config.selectedTags.map((t) => `#${t}`).join(' · ');

    setCompletedStats(null);
    setActiveSession({
      session,
      poolUuids: new Set(pool.map((c) => c.uuid)),
      deckName,
    });
  };

  const handleRateCard = async (
    card: CardRecord,
    rating: RatingName,
    mode: ReviewMode,
  ): Promise<CardRecord> => {
    const updated = await rateCardOfflineFirst(card, rating, mode);
    await applySnapshot();
    if (navigator.onLine) {
      // Background non-blocking sync
      runSync().catch(() => {});
    }
    return updated;
  };

  const handleCreateOrUpdateCard = async (data: CardFields) => {
    if (editingCard) {
      await updateCardOfflineFirst(editingCard, data);
    } else {
      await createCardOfflineFirst(data);
    }
    await applySnapshot();
    if (navigator.onLine) runSync().catch(() => {});
  };

  const handleUpdateCardDirect = async (
    card: CardRecord,
    patch: Partial<CardFields>,
  ): Promise<CardRecord> => {
    const updated = await updateCardOfflineFirst(card, patch);
    await applySnapshot();
    if (navigator.onLine) runSync().catch(() => {});
    return updated;
  };

  const handleDeleteCard = async (uuid: string) => {
    await deleteCardOfflineFirst(uuid);
    await applySnapshot();
    if (navigator.onLine) runSync().catch(() => {});
  };

  const handleBulkDeleteCards = async (uuids: string[]) => {
    for (const uuid of uuids) {
      await deleteCardOfflineFirst(uuid);
    }
    await applySnapshot();
    if (navigator.onLine) runSync().catch(() => {});
  };

  const handleImportCards = async (
    items: Array<{ front: string; back: string; tags?: string[]; context?: string | null }>,
  ) => {
    for (const item of items) {
      await createCardOfflineFirst({
        front: item.front,
        back: item.back,
        context: item.context,
        tags: item.tags || [],
      });
    }
    await applySnapshot();
    if (navigator.onLine) await runSync();
  };

  const handleSeedStarterDeck = async () => {
    await api.seedStarterDeck();
    await runSync(true);
  };

  const handleUpdateProfile = async (patch: { card_style?: CardStyle; speech_lang?: string }) => {
    const nextUser: UserProfile = {
      username: user?.username || 'user',
      card_style: patch.card_style ?? user?.card_style ?? 'sans',
      speech_lang: patch.speech_lang ?? user?.speech_lang ?? 'es-MX',
    };
    setUser(nextUser);
    if (navigator.onLine) {
      try {
        await api.updateProfile(patch);
        await runSync();
      } catch {
        // Keep the optimistic profile in the UI; the next sync will reconcile.
      }
    }
  };

  const handleLogout = async () => {
    try {
      await api.logout();
    } catch {}
    await clearAllLocalData();
    setAuthenticated(false);
    setUser(null);
    setCards([]);
    setActivity([]);
    setPendingCount(0);
    setLastSyncedAt(null);
    setChatCard(null);
    setActiveSession(null);
    setCompletedStats(null);
  };

  if (booting) {
    return (
      <div className="min-h-svh flex items-center justify-center bg-white dark:bg-neutral-950 text-sm text-neutral-400">
        Loading Moon Cards…
      </div>
    );
  }

  if (!authenticated) {
    return (
      <AuthView
        initialized={initialized}
        darkMode={darkMode}
        onAuthenticated={async (loggedInUser) => {
          setUser(loggedInUser);
          setInitialized(true);
          setAuthenticated(true);
          await runSync();
        }}
      />
    );
  }

  const cardStyle: CardStyle = user?.card_style || 'sans';

  return (
    <div className="min-h-svh w-full overflow-x-clip flex flex-col bg-white dark:bg-neutral-950">
      {!activeSession && (
        <Nav
          activeTab={activeTab}
          onSelectTab={(tab) => {
            setCompletedStats(null);
            setActiveTab(tab);
          }}
          onOpenNewCard={() => {
            setEditingCard(null);
            setModalOpen(true);
          }}
          darkMode={darkMode}
          onToggleDark={() => setDarkMode((d) => !d)}
          online={online}
          syncing={syncing}
          pendingCount={pendingCount}
          cardCount={cards.length}
          lastSyncedAt={lastSyncedAt}
          onSync={() => runSync()}
        />
      )}

      <main className="flex-1 flex flex-col">
        {activeSession ? (
          <PracticeSession
            initialSession={activeSession.session}
            poolCards={tagPool}
            chatOpen={!!chatCard}
            onAskCard={setChatCard}
            deckName={activeSession.deckName}
            cardStyle={cardStyle}
            allTags={allTags}
            onRateCard={handleRateCard}
            onUpdateCard={handleUpdateCardDirect}
            onDeleteCard={handleDeleteCard}
            onComplete={(stats) => {
              setActiveSession(null);
              setCompletedStats(stats);
              if (navigator.onLine) runSync().catch(() => {});
            }}
            onExit={() => {
              setActiveSession(null);
              if (navigator.onLine) runSync().catch(() => {});
            }}
          />
        ) : completedStats ? (
          <SessionComplete
            stats={completedStats}
            onDone={() => {
              setCompletedStats(null);
              setActiveTab('practice');
            }}
          />
        ) : activeTab === 'practice' ? (
          <PracticeHome
            cards={cards}
            online={online}
            syncing={syncing}
            pendingCount={pendingCount}
            lastSyncedAt={lastSyncedAt}
            onSync={() => runSync()}
            onStartSession={handleStartSession}
            onSeedStarterDeck={handleSeedStarterDeck}
            onOpenNewCard={() => {
              setEditingCard(null);
              setModalOpen(true);
            }}
          />
        ) : activeTab === 'cards' ? (
          <CardsView
            cards={cards}
            cardStyle={cardStyle}
            onAskCard={setChatCard}
            onEditCard={(c) => {
              setEditingCard(c);
              setModalOpen(true);
            }}
            onNewCard={() => {
              setEditingCard(null);
              setModalOpen(true);
            }}
            onToggleFlag={(c) => {
              handleUpdateCardDirect(c, { flagged: !c.flagged });
            }}
            onDeleteCard={handleDeleteCard}
            onBulkDeleteCards={handleBulkDeleteCards}
            onImportCards={handleImportCards}
          />
        ) : (
          <SettingsView
            user={user}
            cardCount={cards.length}
            online={online}
            syncing={syncing}
            pendingCount={pendingCount}
            lastSyncedAt={lastSyncedAt}
            activity={activity}
            onSync={() => runSync()}
            onUpdateProfile={handleUpdateProfile}
            onSeedStarterDeck={handleSeedStarterDeck}
            onLogout={handleLogout}
          />
        )}
      </main>

      <CardEditModal
        open={modalOpen}
        card={editingCard}
        allTags={allTags}
        cardStyle={cardStyle}
        onClose={() => {
          setModalOpen(false);
          setEditingCard(null);
        }}
        onSave={handleCreateOrUpdateCard}
        onAskCard={setChatCard}
        onDelete={editingCard ? () => handleDeleteCard(editingCard.uuid) : undefined}
      />
      {chatCard && (
        <CardChatSheet
          key={chatCard.uuid}
          card={cards.find((c) => c.uuid === chatCard.uuid) ?? chatCard}
          online={online}
          onClose={() => setChatCard(null)}
          onChat={async (request) => {
            // Give D1 the latest offline edits before the agent looks up the card.
            if (pendingCount) await runSync(true);
            return api.chat(request);
          }}
          onCardsMutated={handleCardsMutated}
        />
      )}
    </div>
  );
}
