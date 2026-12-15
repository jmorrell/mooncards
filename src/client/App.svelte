<script lang="ts">
  import { onMount } from 'svelte';
  import {
    computeStudyStats,
    practiceBuildSession,
    storeCheckChatPrecondition,
    storeSyncFinish,
    storeSyncRequest,
    type CardRecord,
    type CardStyle,
    type DailyActivity,
    type PracticeConfig,
    type RatingName,
    type ReviewMode,
    type StudySession,
    type SyncCoordinatorState,
    type UserProfile,
  } from '../shared/core.js';
  import { api, ApiError } from './lib/api.js';
  import { clearAllLocalData, setMeta } from './lib/db.js';
  import {
    createCardOfflineFirst,
    deleteCardOfflineFirst,
    loadLocalSnapshot,
    rateCardOfflineFirst,
    syncWithServer,
    updateCardOfflineFirst,
    type LocalSnapshot,
  } from './lib/sync.js';
  import Nav from './components/Nav.svelte';
  import CardEditModal from './components/CardEditModal.svelte';
  import CardChatSheet from './components/CardChatSheet.svelte';
  import AuthView from './views/AuthView.svelte';
  import PracticeHome from './views/PracticeHome.svelte';
  import PracticeSession from './views/PracticeSession.svelte';
  import SessionComplete from './views/SessionComplete.svelte';
  import CardsView from './views/CardsView.svelte';
  import SettingsView from './views/SettingsView.svelte';

  type TabId = 'practice' | 'cards' | 'settings';
  type Phase = 'home' | 'session' | 'complete';
  type ToastTone = 'info' | 'success' | 'error';

  interface CardSaveInput {
    front: string;
    back: string;
    tags: string[];
    context: string | null;
    flagged: boolean;
  }

  const DEFAULT_PRACTICE_CONFIG: PracticeConfig = {
    selected_tags: [],
    card_count: 20,
    reverse_cards: false,
    multiple_choice: false,
    shuffle: true,
    queue_mode: 'mix',
  };

  let booting = $state(true);
  let initialized = $state(true);
  let authenticated = $state(false);
  let user = $state<UserProfile | null>(null);

  let cards = $state<CardRecord[]>([]);
  let activity = $state<DailyActivity[]>([]);
  let lastSyncedAt: string | null = $state(null);
  let pendingCount = $state(0);

  let online = $state(typeof navigator !== 'undefined' ? navigator.onLine : true);
  let syncing = $state(false);
  let seeding = $state(false);

  let activeTab = $state<TabId>('practice');
  let phase = $state<Phase>('home');
  let session = $state<StudySession | null>(null);
  let lastPracticeConfig = $state<PracticeConfig>({
    ...DEFAULT_PRACTICE_CONFIG,
    selected_tags: [],
  });

  let editOpen = $state(false);
  let editingCard = $state<CardRecord | null>(null);
  let chatCard = $state<CardRecord | null>(null);

  let toast = $state<{ message: string; tone: ToastTone } | null>(null);
  let toastTimer: number | null = null;
  let syncTimer: number | null = null;

  let syncInFlight = false;
  let syncAgain = false;
  let freshRequested = false;
  let activeSync: Promise<boolean> | null = null;
  let lastSyncError: unknown = null;

  let cardStyle = $derived(user?.card_style ?? 'sans');
  let speechLang = $derived(user?.speech_lang ?? 'es-MX');

  let allTags = $derived(
    Array.from(new Set(cards.flatMap((card) => card.tags))).sort((a, b) => a.localeCompare(b)),
  );

  let dueCount = $derived(computeStudyStats(cards, [], Date.now()).due_now);

  let activeChatCard = $derived(
    chatCard ? (cards.find((card) => card.uuid === chatCard!.uuid) ?? chatCard) : null,
  );

  function toastToneClass(tone: ToastTone): string {
    if (tone === 'error') {
      return 'border-red-200 bg-red-50 text-red-800 dark:border-red-900 dark:bg-red-950/90 dark:text-red-200';
    }
    if (tone === 'success') {
      return 'border-green-200 bg-green-50 text-green-800 dark:border-green-900 dark:bg-green-950/90 dark:text-green-200';
    }
    return 'border-neutral-200 bg-white text-neutral-800 dark:border-neutral-700 dark:bg-neutral-900 dark:text-neutral-100';
  }

  function showToast(message: string, tone: ToastTone = 'info'): void {
    toast = { message, tone };
    if (toastTimer !== null) window.clearTimeout(toastTimer);
    toastTimer = window.setTimeout(() => {
      toast = null;
      toastTimer = null;
    }, 3200);
  }

  function applyLocalSnapshot(snap: LocalSnapshot): void {
    cards = snap.cards;
    activity = snap.activity;
    if (snap.user) user = snap.user;
    lastSyncedAt = snap.lastSyncedAt;
    pendingCount = snap.pendingCount;
  }

  async function refreshSnapshot(): Promise<void> {
    const snap = await loadLocalSnapshot();
    applyLocalSnapshot(snap);
  }

  function syncCoordinatorState(): SyncCoordinatorState {
    return {
      in_flight: syncInFlight,
      sync_again: syncAgain,
      fresh_requested: freshRequested,
    };
  }

  function applySyncCoordinator(state: SyncCoordinatorState): void {
    syncInFlight = state.in_flight;
    syncAgain = state.sync_again;
    freshRequested = state.fresh_requested;
  }

  function requestSync(fresh = false): Promise<boolean> {
    if (!online || !authenticated) return Promise.resolve(false);
    const start = storeSyncRequest(syncCoordinatorState(), fresh);
    applySyncCoordinator(start.state);
    if (start.action === 'wait_in_flight') {
      return activeSync ?? Promise.resolve(false);
    }
    syncing = true;
    activeSync = (async () => {
      let ok = true;
      try {
        let keepRunning = true;
        while (keepRunning) {
          const useFresh = freshRequested;
          freshRequested = false;
          const snap = await syncWithServer(useFresh);
          applyLocalSnapshot(snap);
          lastSyncError = null;
          const finish = storeSyncFinish(
            syncCoordinatorState(),
            online,
            snap.pendingCount,
          );
          applySyncCoordinator(finish.state);
          keepRunning =
            finish.action === 'run_again' && online && authenticated;
        }
      } catch (err) {
        ok = false;
        lastSyncError = err;
        if (err instanceof ApiError && err.status === 401) {
          authenticated = false;
          user = null;
        }
      } finally {
        const done = storeSyncFinish(syncCoordinatorState(), false, 0);
        applySyncCoordinator(done.state);
        syncing = false;
        activeSync = null;
      }
      return ok;
    })();
    return activeSync;
  }

  async function handleSync(fresh = false, manual = false): Promise<void> {
    if (!online) {
      if (manual) showToast('You’re offline. Changes stay queued on this device.', 'info');
      return;
    }
    if (!authenticated) return;
    const ok = await requestSync(fresh);
    if (!ok && manual) {
      if (lastSyncError instanceof ApiError && lastSyncError.status === 401) {
        showToast('Your session expired. Please sign in again.', 'error');
      } else {
        showToast(
          lastSyncError instanceof Error ? lastSyncError.message : 'Sync failed. Try again.',
          'error',
        );
      }
    }
  }

  function scheduleSync(delay = 700): void {
    if (syncTimer !== null) {
      window.clearTimeout(syncTimer);
      syncTimer = null;
    }
    if (!online || !authenticated) return;
    syncTimer = window.setTimeout(() => {
      syncTimer = null;
      void handleSync(false, false);
    }, delay);
  }

  async function handleCardsMutated(): Promise<void> {
    if (!online) throw new Error('You’re offline.');
    if (!authenticated) throw new Error('Not signed in.');
    const ok = await requestSync(true);
    if (!ok) {
      throw lastSyncError instanceof Error ? lastSyncError : new Error('Sync failed.');
    }
    await refreshSnapshot();
  }

  async function handleAuthenticated(profile: UserProfile): Promise<void> {
    user = profile;
    initialized = true;
    authenticated = true;
    try {
      await Promise.all([setMeta('user', profile), setMeta('authenticated', true)]);
    } catch {
      // IndexedDB can be unavailable in private browsing; sync still updates memory.
    }
    await handleSync(true, false);
  }

  async function handleLogout(): Promise<void> {
    if (syncTimer !== null) {
      window.clearTimeout(syncTimer);
      syncTimer = null;
    }
    try {
      if (online) await api.logout();
    } catch {
      // Local logout still proceeds if the network request fails.
    }
    try {
      await clearAllLocalData();
    } catch {
      // Clear in-memory state even if IndexedDB clearing fails.
    }
    authenticated = false;
    user = null;
    cards = [];
    activity = [];
    pendingCount = 0;
    lastSyncedAt = null;
    initialized = true;
    activeTab = 'practice';
    phase = 'home';
    session = null;
    editOpen = false;
    editingCard = null;
    chatCard = null;
    lastPracticeConfig = { ...DEFAULT_PRACTICE_CONFIG, selected_tags: [] };
  }

  function handleUserUpdated(profile: UserProfile): void {
    user = profile;
    void setMeta('user', profile).catch(() => {});
  }

  async function handleSeedStarter(): Promise<void> {
    if (seeding) return;
    if (!online) {
      showToast('Connect to the internet to load the starter deck.', 'error');
      return;
    }
    seeding = true;
    try {
      const result = await api.seedStarterDeck();
      const ok = await requestSync(true);
      if (ok) {
        showToast(
          `${result.created_count} added · ${result.skipped_count} already in your deck`,
          'success',
        );
      } else {
        showToast('Starter deck added, but cards couldn’t be downloaded yet.', 'error');
      }
    } catch (err) {
      showToast(
        err instanceof Error ? err.message : 'Could not load the starter deck.',
        'error',
      );
    } finally {
      seeding = false;
    }
  }

  function handleStartSession(config: PracticeConfig, ahead = false): void {
    lastPracticeConfig = {
      ...config,
      selected_tags: [...config.selected_tags],
    };
    const now = Date.now();
    const next = practiceBuildSession(cards, config, now, ahead, now);
    if (next.items.length === 0) {
      showToast('No cards are ready for this selection.', 'info');
      return;
    }
    session = next;
    phase = 'session';
  }

  function handlePracticeAgain(): void {
    const next = practiceBuildSession(cards, lastPracticeConfig, Date.now(), false, Date.now());
    if (next.items.length === 0) {
      session = null;
      phase = 'home';
      showToast('No cards are ready for another run. Try Practice Ahead or adjust your deck.', 'info');
      return;
    }
    session = next;
    phase = 'session';
  }

  function handleSessionUpdate(next: StudySession): void {
    session = next;
    if (next.finished) {
      phase = 'complete';
      scheduleSync(0);
    }
  }

  function handleExitSession(): void {
    session = null;
    phase = 'home';
    activeTab = 'practice';
    scheduleSync(0);
  }

  function handleBackHome(): void {
    session = null;
    phase = 'home';
    activeTab = 'practice';
    scheduleSync(0);
  }

  async function handleRateCard(
    card: CardRecord,
    rating: RatingName,
    mode: ReviewMode,
  ): Promise<CardRecord> {
    const updated = await rateCardOfflineFirst(card, rating, mode);
    await refreshSnapshot();
    scheduleSync();
    return updated;
  }

  async function handleToggleFlag(card: CardRecord): Promise<CardRecord> {
    const updated = await updateCardOfflineFirst(card, { flagged: !card.flagged });
    await refreshSnapshot();
    scheduleSync();
    return updated;
  }

  async function handleToggleFlagVoid(card: CardRecord): Promise<void> {
    await handleToggleFlag(card);
  }

  async function handleSaveCard(input: CardSaveInput): Promise<void> {
    if (editingCard) {
      await updateCardOfflineFirst(editingCard, input);
      showToast('Card updated', 'success');
    } else {
      await createCardOfflineFirst(input);
      showToast('Card created', 'success');
    }
    await refreshSnapshot();
    scheduleSync();
  }

  async function handleDeleteCard(uuid: string): Promise<void> {
    await deleteCardOfflineFirst(uuid);
    await refreshSnapshot();
    scheduleSync();
  }

  async function handleDeleteFromModal(uuid: string): Promise<void> {
    await handleDeleteCard(uuid);
    showToast('Card deleted', 'success');
  }

  async function handleDeleteCards(uuids: string[]): Promise<void> {
    for (const uuid of uuids) {
      await deleteCardOfflineFirst(uuid);
    }
    await refreshSnapshot();
    scheduleSync();
  }

  function handleEditCard(card: CardRecord): void {
    editingCard = card;
    editOpen = true;
  }

  function handleNewCard(): void {
    editingCard = null;
    editOpen = true;
  }

  function closeEditModal(): void {
    editOpen = false;
    editingCard = null;
  }

  function lastSyncErrorText(): string | null {
    if (lastSyncError instanceof Error && lastSyncError.message) {
      return lastSyncError.message;
    }
    if (typeof lastSyncError === 'string' && lastSyncError) {
      return lastSyncError;
    }
    return null;
  }

  async function ensureChatReady(): Promise<string | null> {
    const guard = storeCheckChatPrecondition(
      online,
      authenticated,
      pendingCount,
      lastSyncErrorText(),
    );
    if (guard.status === 'proceed') return null;
    if (guard.status === 'blocked_offline') {
      return 'Connect to the internet to ask AI about this card.';
    }
    if (guard.status === 'blocked_error') {
      return guard.error ?? 'Chat is unavailable right now.';
    }
    await requestSync(true);
    const next = storeCheckChatPrecondition(
      online,
      authenticated,
      pendingCount,
      lastSyncErrorText(),
    );
    if (next.status === 'proceed') return null;
    if (next.status === 'blocked_offline') {
      return 'Connect to the internet to ask AI about this card.';
    }
    if (next.status === 'blocked_error') {
      return next.error ?? 'Chat is unavailable right now.';
    }
    return (
      lastSyncErrorText() ??
      'Sync your changes before asking AI about this card.'
    );
  }

  function handleAskCard(card: CardRecord): void {
    const guard = storeCheckChatPrecondition(
      online,
      authenticated,
      pendingCount,
      lastSyncErrorText(),
    );
    if (guard.status === 'proceed') {
      chatCard = card;
      return;
    }
    if (guard.status === 'blocked_offline') {
      showToast('Connect to the internet to ask AI about this card.', 'error');
      return;
    }
    if (guard.status === 'blocked_error') {
      showToast(guard.error ?? 'Chat is unavailable right now.', 'error');
      return;
    }
    void ensureChatReady().then((message) => {
      if (message) {
        showToast(message, 'error');
        return;
      }
      chatCard = card;
    });
  }

  function handleTabChange(tab: TabId): void {
    activeTab = tab;
  }

  onMount(() => {
    let cancelled = false;
    online = navigator.onLine;

    void (async () => {
      let snap: LocalSnapshot;
      try {
        snap = await loadLocalSnapshot();
        if (cancelled) return;
        applyLocalSnapshot(snap);
      } catch {
        snap = {
          cards: [],
          activity: [],
          user: null,
          lastSyncedAt: null,
          pendingCount: 0,
        };
      }

      const cachedAuth = Boolean(snap.user);
      if (cachedAuth && typeof navigator !== 'undefined' && !navigator.onLine) {
        if (!cancelled) {
          authenticated = true;
          if (snap.user) user = snap.user;
          booting = false;
        }
        return;
      }

      try {
        const status = await api.authStatus();
        if (cancelled) return;
        initialized = status.initialized;
        authenticated = status.authenticated;
        if (status.authenticated) {
          if (status.user) user = status.user;
          booting = false;
          void handleSync(true, false);
        } else {
          user = null;
          booting = false;
        }
      } catch {
        if (!cancelled) {
          if (cachedAuth) {
            authenticated = true;
            if (snap.user) user = snap.user;
          }
          booting = false;
        }
      }
    })();

    const handleOnline = () => {
      online = true;
      if (authenticated) void handleSync(false, false);
    };
    const handleOffline = () => {
      online = false;
    };
    const handleVisibility = () => {
      if (document.visibilityState === 'visible' && navigator.onLine && authenticated) {
        void handleSync(false, false);
      }
    };
    const handleFocus = () => {
      if (navigator.onLine && authenticated) {
        void handleSync(false, false);
      }
    };

    window.addEventListener('online', handleOnline);
    window.addEventListener('offline', handleOffline);
    window.addEventListener('focus', handleFocus);
    document.addEventListener('visibilitychange', handleVisibility);

    return () => {
      cancelled = true;
      window.removeEventListener('online', handleOnline);
      window.removeEventListener('offline', handleOffline);
      window.removeEventListener('focus', handleFocus);
      document.removeEventListener('visibilitychange', handleVisibility);
      if (syncTimer !== null) window.clearTimeout(syncTimer);
      if (toastTimer !== null) window.clearTimeout(toastTimer);
    };
  });
</script>

{#if booting}
  <div
    class="flex min-h-svh items-center justify-center bg-white text-sm text-neutral-400 dark:bg-neutral-950"
  >
    Loading Moon Cards…
  </div>
{:else if !authenticated}
  <AuthView
    {initialized}
    onAuthenticated={(profile: UserProfile) => {
      void handleAuthenticated(profile);
    }}
  />
{:else}
  <div class="flex min-h-svh w-full flex-col overflow-x-clip bg-white dark:bg-neutral-950">
    {#if phase === 'home'}
      <Nav
        {activeTab}
        onTabChange={handleTabChange}
        {dueCount}
        totalCards={cards.length}
        {online}
        {syncing}
        {pendingCount}
        {lastSyncedAt}
        onSync={() => {
          void handleSync(true, true);
        }}
        onNewCard={handleNewCard}
      />
    {/if}

    <main class="flex flex-1 flex-col">
      {#if phase === 'session' && session}
        <PracticeSession
          {session}
          {cards}
          {cardStyle}
          {speechLang}
          {online}
          onRate={handleRateCard}
          onToggleFlag={handleToggleFlag}
          onEditCard={handleEditCard}
          onAskCard={handleAskCard}
          onSessionUpdate={handleSessionUpdate}
          onExit={handleExitSession}
        />
      {:else if phase === 'complete' && session}
        <SessionComplete
          {session}
          onBackHome={handleBackHome}
          onPracticeAgain={handlePracticeAgain}
        />
      {:else if activeTab === 'practice'}
        <PracticeHome
          {cards}
          {activity}
          onStartSession={handleStartSession}
          onNewCard={handleNewCard}
          onSeedStarter={handleSeedStarter}
          {seeding}
          {online}
        />
      {:else if activeTab === 'cards'}
        <CardsView
          {cards}
          {cardStyle}
          {online}
          onNewCard={handleNewCard}
          onEditCard={handleEditCard}
          onToggleFlag={handleToggleFlagVoid}
          onDeleteCards={handleDeleteCards}
          onAskCard={handleAskCard}
        />
      {:else if user}
        <SettingsView
          {user}
          {cards}
          {activity}
          {online}
          {syncing}
          {pendingCount}
          {lastSyncedAt}
          onSync={() => handleSync(true, true)}
          onUserUpdated={handleUserUpdated}
          onSeedStarter={handleSeedStarter}
          {seeding}
          onLoggedOut={handleLogout}
        />
      {/if}
    </main>

    {#if editOpen}
      {#key editingCard?.uuid ?? 'new'}
        <CardEditModal
          card={editingCard}
          existingTags={allTags}
          onClose={closeEditModal}
          onSave={handleSaveCard}
          onDelete={handleDeleteFromModal}
        />
      {/key}
    {/if}

    {#if activeChatCard}
      {#key chatCard?.uuid ?? activeChatCard.uuid}
        <CardChatSheet
          card={activeChatCard}
          {online}
          ensureChatReady={ensureChatReady}
          onClose={() => {
            chatCard = null;
          }}
          onMutated={handleCardsMutated}
        />
      {/key}
    {/if}

    {#if toast}
      <div class="pointer-events-none fixed inset-x-0 bottom-20 z-[70] flex justify-center px-4 sm:bottom-6">
        <div
          role="status"
          aria-live="polite"
          class="pointer-events-auto max-w-md rounded-xl border px-4 py-2.5 text-sm shadow-lg {toastToneClass(
            toast.tone,
          )}"
        >
          {toast.message}
        </div>
      </div>
    {/if}
  </div>
{/if}
