<script lang="ts">
  import {
    Bot,
    Check,
    CloudDownload,
    Copy,
    Cpu,
    KeyRound,
    LogOut,
    RefreshCw,
    ShieldCheck,
    Sparkles,
    Trash2,
    Type,
    Volume2,
    Wifi,
    WifiOff,
  } from 'lucide-svelte';
  import { api, ApiError } from '../lib/api.js';
  import { copyTextToClipboard } from '../lib/clipboard.js';
  import { buildMcpConfig, computeStudyStats } from '../../shared/core.js';
  import type {
    ApiKeyInfo,
    CardRecord,
    CardStyle,
    DailyActivity,
    UserProfile,
  } from '../../shared/core.js';

  interface Props {
    user: UserProfile;
    cards: CardRecord[];
    activity: DailyActivity[];
    online: boolean;
    syncing: boolean;
    pendingCount: number;
    lastSyncedAt: string | null;
    onSync: () => Promise<void>;
    onUserUpdated: (user: UserProfile) => void;
    onSeedStarter: () => Promise<void>;
    seeding: boolean;
    onLoggedOut: () => Promise<void>;
  }

  let {
    user,
    cards,
    activity,
    online,
    syncing,
    pendingCount,
    lastSyncedAt,
    onSync,
    onUserUpdated,
    onSeedStarter,
    seeding,
    onLoggedOut,
  }: Props = $props();

  const SPEECH_LANGS = ['es-MX', 'es-ES', 'en-US', 'fr-FR', 'ja-JP', 'de-DE', 'pt-BR'];
  const STYLES: CardStyle[] = ['sans', 'serif', 'mono'];

  let nowMs = $state(Date.now());
  let syncError = $state<string | null>(null);
  let syncingLocal = $state(false);

  let profileSaving = $state(false);
  let profileMessage = $state('');
  let profileError = $state<string | null>(null);

  let seedMessage = $state('');
  let seedError = $state<string | null>(null);

  let keys = $state<ApiKeyInfo[]>([]);
  let keysLoading = $state(false);
  let keysError = $state<string | null>(null);
  let newKeyName = $state('Claude / MCP Agent');
  let mintedKey = $state<string | null>(null);
  let minting = $state(false);
  let revokingId = $state<number | null>(null);
  let copiedId = $state<string | null>(null);
  let copyTimer: ReturnType<typeof setTimeout> | undefined;

  let currentPassword = $state('');
  let newPassword = $state('');
  let confirmPassword = $state('');
  let passwordSaving = $state(false);
  let passwordMessage = $state('');
  let passwordError = $state<string | null>(null);

  let signingOut = $state(false);
  let logoutError = $state<string | null>(null);

  const origin = typeof window !== 'undefined' ? window.location.origin : '';
  const mcpUrl = `${origin}/mcp`;
  const mcpConfig = $derived(
    buildMcpConfig(origin, mintedKey ?? 'YOUR_API_KEY_HERE'),
  );
  const speechOptions = $derived(
    Array.from(new Set([...SPEECH_LANGS, user.speech_lang])),
  );

  const stats = $derived(computeStudyStats(cards, activity, nowMs));

  const heatmapDays = $derived.by(() => {
    const counts = new Map<string, number>();
    for (const entry of activity) {
      counts.set(entry.date, entry.count);
    }
    const dayMs = 86_400_000;
    const today = new Date(nowMs);
    const startUtc = Date.UTC(
      today.getUTCFullYear(),
      today.getUTCMonth(),
      today.getUTCDate(),
    );
    const days: Array<{ date: string; count: number }> = [];
    for (let i = 89; i >= 0; i -= 1) {
      const date = new Date(startUtc - i * dayMs).toISOString().slice(0, 10);
      days.push({ date, count: counts.get(date) ?? 0 });
    }
    return days;
  });

  const totalReviews90 = $derived(
    heatmapDays.reduce((sum, day) => sum + day.count, 0),
  );

  $effect(() => {
    const timer = setInterval(() => {
      nowMs = Date.now();
    }, 60_000);
    return () => clearInterval(timer);
  });

  $effect(() => {
    if (!online) return;
    let cancelled = false;
    keysLoading = true;
    keysError = null;
    api
      .listKeys()
      .then((res) => {
        if (!cancelled) keys = res.keys;
      })
      .catch((err: unknown) => {
        if (!cancelled) keysError = errorMessage(err);
      })
      .finally(() => {
        if (!cancelled) keysLoading = false;
      });
    return () => {
      cancelled = true;
    };
  });

  $effect(() => {
    return () => {
      if (copyTimer) clearTimeout(copyTimer);
    };
  });

  function errorMessage(err: unknown): string {
    if (err instanceof ApiError) return err.message;
    if (err instanceof Error) return err.message;
    return 'Something went wrong.';
  }

  function formatRelativeTime(iso: string | null): string {
    if (!iso) return 'Never';
    const ts = new Date(iso).getTime();
    if (Number.isNaN(ts)) return iso;
    const diff = Math.max(0, Date.now() - ts);
    if (diff < 60_000) return 'Just now';
    const minutes = Math.floor(diff / 60_000);
    if (minutes < 60) return `${minutes}m ago`;
    const hours = Math.floor(minutes / 60);
    if (hours < 24) return `${hours}h ago`;
    const days = Math.floor(hours / 24);
    return `${days}d ago`;
  }

  function heatTone(count: number): string {
    if (count === 0) return 'bg-neutral-100 dark:bg-neutral-800';
    if (count < 5) return 'bg-green-200 dark:bg-green-900';
    if (count < 15) return 'bg-green-400 dark:bg-green-700';
    return 'bg-green-600 dark:bg-green-500';
  }

  async function copyValue(id: string, value: string): Promise<void> {
    const ok = await copyTextToClipboard(value);
    if (!ok) return;
    copiedId = id;
    if (copyTimer) clearTimeout(copyTimer);
    copyTimer = setTimeout(() => {
      copiedId = null;
    }, 2000);
  }

  async function handleSync(): Promise<void> {
    if (!online || syncing || syncingLocal) return;
    syncError = null;
    syncingLocal = true;
    try {
      await onSync();
    } catch (err) {
      syncError = errorMessage(err);
    } finally {
      syncingLocal = false;
    }
  }

  async function updateProfile(patch: {
    card_style?: CardStyle;
    speech_lang?: string;
  }): Promise<void> {
    if (profileSaving || !online) return;
    profileSaving = true;
    profileMessage = '';
    profileError = null;
    try {
      const res = await api.updateProfile(patch);
      onUserUpdated(res.user);
      profileMessage = 'Preferences saved.';
    } catch (err) {
      profileError = errorMessage(err);
    } finally {
      profileSaving = false;
    }
  }

  async function handleSeedStarter(): Promise<void> {
    if (!online || seeding) return;
    seedMessage = '';
    seedError = null;
    try {
      await onSeedStarter();
      seedMessage = 'Starter deck loaded.';
    } catch (err) {
      seedError = errorMessage(err);
    }
  }

  async function handleMintKey(): Promise<void> {
    if (!online || minting) return;
    minting = true;
    keysError = null;
    try {
      const name = newKeyName.trim() || 'MCP Agent';
      const res = await api.mintKey(name);
      mintedKey = res.api_key;
      keys = [res.key, ...keys];
      newKeyName = '';
    } catch (err) {
      keysError = errorMessage(err);
    } finally {
      minting = false;
    }
  }

  async function handleRevokeKey(key: ApiKeyInfo): Promise<void> {
    if (revokingId !== null) return;
    const confirmed = confirm(
      `Revoke API key "${key.name}"? Any MCP client using it will stop working.`,
    );
    if (!confirmed) return;
    revokingId = key.id;
    keysError = null;
    try {
      await api.revokeKey(key.id);
      keys = keys.filter((k) => k.id !== key.id);
    } catch (err) {
      keysError = errorMessage(err);
    } finally {
      revokingId = null;
    }
  }

  async function handleChangePassword(): Promise<void> {
    if (passwordSaving) return;
    passwordMessage = '';
    passwordError = null;
    if (!currentPassword || !newPassword) {
      passwordError = 'Enter your current and new password.';
      return;
    }
    if (newPassword !== confirmPassword) {
      passwordError = 'New passwords do not match.';
      return;
    }
    passwordSaving = true;
    try {
      await api.changePassword(currentPassword, newPassword);
      passwordMessage = 'Password updated.';
      currentPassword = '';
      newPassword = '';
      confirmPassword = '';
    } catch (err) {
      passwordError = errorMessage(err);
    } finally {
      passwordSaving = false;
    }
  }

  async function handleLogout(): Promise<void> {
    if (signingOut) return;
    signingOut = true;
    logoutError = null;
    try {
      await onLoggedOut();
    } catch (err) {
      logoutError = errorMessage(err);
    } finally {
      signingOut = false;
    }
  }
</script>

<div class="w-full max-w-2xl mx-auto px-4 py-6 pb-24 sm:pb-12 flex flex-col gap-6">
  <div class="flex flex-col gap-2">
    <div class="inline-flex items-center gap-1.5 self-start rounded-full border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3 py-1 text-[11px] font-medium text-neutral-600 dark:text-neutral-300">
      <Cpu size={12} class="text-green-600 dark:text-green-400" />
      MoonBit Core · Svelte 5 · SQLite Durable Object
    </div>
    <h1 class="text-lg font-semibold text-neutral-900 dark:text-neutral-100">Settings</h1>
  </div>

  <!-- Deck stats + activity heatmap -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
    <div class="flex items-center justify-between gap-2">
      <h2 class="text-base font-semibold text-neutral-900 dark:text-neutral-100">Deck Overview</h2>
      <span class="text-xs text-neutral-500 dark:text-neutral-400 tabular-nums">
        {stats.reviews_last_30_days} reviews in last 30 days
      </span>
    </div>

    <div class="grid grid-cols-2 sm:grid-cols-3 gap-2.5 text-center">
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-neutral-900 dark:text-neutral-100">{stats.total_cards}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Total cards</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-amber-600 dark:text-amber-400">{stats.due_now}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Due now</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-sky-600 dark:text-sky-400">{stats.new_cards}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">New</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-neutral-900 dark:text-neutral-100">{stats.scheduled_cards}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Scheduled</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-orange-500">{stats.flagged_count}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Flagged</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-green-600 dark:text-green-400">{totalReviews90}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Reviews (90d)</div>
      </div>
    </div>

    <div>
      <div class="flex items-center justify-between mb-2">
        <span class="text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
          90-day review activity
        </span>
        <span class="text-[11px] text-neutral-400">Less → More</span>
      </div>
      <div class="grid grid-cols-[repeat(15,minmax(0,1fr))] gap-1">
        {#each heatmapDays as day (day.date)}
          <div
            title={`${day.date}: ${day.count} review${day.count === 1 ? '' : 's'}`}
            class="aspect-square rounded-[3px] {heatTone(day.count)}"
          ></div>
        {/each}
      </div>
    </div>
  </section>

  <!-- Sync status -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
    <div class="flex items-start justify-between gap-3">
      <div>
        <h2 class="text-base font-semibold flex items-center gap-2 text-neutral-900 dark:text-neutral-100">
          {#if online}
            <Wifi size={16} class="text-green-600" />
            Sync Status
          {:else}
            <WifiOff size={16} class="text-amber-600" />
            Sync Status
          {/if}
        </h2>
        <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
          Cards and FSRS scheduling work offline locally. Sync to back up and reconcile across devices.
        </p>
      </div>
      <span
        class="shrink-0 rounded-full px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wider {online
          ? 'bg-green-100 text-green-800 dark:bg-green-950 dark:text-green-300'
          : 'bg-amber-100 text-amber-800 dark:bg-amber-950 dark:text-amber-300'}"
      >
        {online ? 'Online' : 'Offline'}
      </span>
    </div>

    <div class="grid grid-cols-3 gap-2.5 text-center">
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-neutral-900 dark:text-neutral-100">{pendingCount}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Pending changes</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-sm font-semibold mt-1 text-neutral-900 dark:text-neutral-100">{formatRelativeTime(lastSyncedAt)}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Last synced</div>
      </div>
      <div class="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
        <div class="text-xl font-bold tabular-nums text-neutral-900 dark:text-neutral-100">{stats.total_cards}</div>
        <div class="text-[11px] text-neutral-500 dark:text-neutral-400">Cards cached</div>
      </div>
    </div>

    {#if syncError}
      <div class="rounded-lg border border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 px-3 py-2 text-xs text-red-700 dark:text-red-300">
        {syncError}
      </div>
    {/if}

    <button
      type="button"
      onclick={() => void handleSync()}
      disabled={!online || syncing || syncingLocal}
      class="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-green-600 hover:bg-green-700 text-white py-3 text-sm font-semibold disabled:opacity-50"
    >
      {#if syncing || syncingLocal}
        <RefreshCw size={16} class="animate-spin" />
        Syncing…
      {:else}
        <CloudDownload size={16} />
        {online ? 'Sync Now' : 'Offline — sync when reconnected'}
      {/if}
    </button>
  </section>

  <!-- Appearance & Speech -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
    <h2 class="text-base font-semibold text-neutral-900 dark:text-neutral-100">Appearance &amp; Speech</h2>

    <div class="flex items-center justify-between gap-4">
      <div>
        <div class="text-sm font-medium flex items-center gap-1.5 text-neutral-900 dark:text-neutral-100">
          <Type size={14} class="text-neutral-400" />
          Card font
        </div>
        <div class="text-xs text-neutral-500 dark:text-neutral-400">Typography used while studying</div>
      </div>
      <div class="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-700 overflow-hidden text-xs font-medium shrink-0">
        {#each STYLES as style (style)}
          <button
            type="button"
            onclick={() => void updateProfile({ card_style: style })}
            disabled={!online || profileSaving}
            aria-pressed={user.card_style === style}
            class="px-3 py-1.5 capitalize disabled:opacity-50 {(user.card_style ?? 'sans') === style
              ? 'bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900'
              : 'text-neutral-600 dark:text-neutral-400 hover:bg-neutral-50 dark:hover:bg-neutral-800'}"
          >
            {style}
          </button>
        {/each}
      </div>
    </div>

    <div class="flex items-center justify-between gap-4 pt-3 border-t border-neutral-100 dark:border-neutral-800">
      <div>
        <label for="speech-lang" class="text-sm font-medium flex items-center gap-1.5 text-neutral-900 dark:text-neutral-100">
          <Volume2 size={14} class="text-neutral-400" />
          Speech language
        </label>
        <div class="text-xs text-neutral-500 dark:text-neutral-400">Used for text-to-speech pronunciation</div>
      </div>
      <select
        id="speech-lang"
        value={user.speech_lang}
        disabled={!online || profileSaving}
        onchange={(event) => void updateProfile({ speech_lang: event.currentTarget.value })}
        class="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-2.5 py-1.5 text-xs font-medium text-neutral-900 dark:text-neutral-100 disabled:opacity-50"
      >
        {#each speechOptions as lang (lang)}
          <option value={lang}>{lang}</option>
        {/each}
      </select>
    </div>

    {#if !online}
      <p class="text-xs text-neutral-500 dark:text-neutral-400">
        Connect to the internet to change appearance and speech preferences.
      </p>
    {/if}
    {#if profileError}
      <div class="rounded-lg border border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 px-3 py-2 text-xs text-red-700 dark:text-red-300">
        {profileError}
      </div>
    {/if}
    {#if profileMessage}
      <div class="text-xs text-green-600 dark:text-green-400">{profileMessage}</div>
    {/if}
  </section>

  <!-- Starter Deck -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-3">
    <div>
      <h2 class="text-base font-semibold text-neutral-900 dark:text-neutral-100">Starter Deck</h2>
      <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
        Load 20 Mexican Spanish starter cards to try out scheduling and practice right away.
      </p>
    </div>
    <button
      type="button"
      onclick={() => void handleSeedStarter()}
      disabled={!online || seeding}
      class="inline-flex items-center justify-center gap-1.5 self-start rounded-lg border border-neutral-300 dark:border-neutral-700 px-3 py-2 text-xs font-semibold text-neutral-800 dark:text-neutral-200 hover:bg-neutral-50 dark:hover:bg-neutral-800 disabled:opacity-50"
    >
      <Sparkles size={14} class="text-green-600" />
      {seeding ? 'Loading starter cards…' : 'Load 20 Mexican Spanish starter cards'}
    </button>
    {#if seedError}
      <div class="rounded-lg border border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 px-3 py-2 text-xs text-red-700 dark:text-red-300">
        {seedError}
      </div>
    {/if}
    {#if seedMessage}
      <div class="text-xs text-green-600 dark:text-green-400">{seedMessage}</div>
    {/if}
  </section>

  <!-- MCP & API Keys -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
    <div>
      <h2 class="text-base font-semibold flex items-center gap-2 text-neutral-900 dark:text-neutral-100">
        <Bot size={16} class="text-green-600" />
        MCP &amp; API Keys
      </h2>
      <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
        Connect Claude, Cursor, or other MCP clients to create, edit, tag, and inspect your flashcards.
      </p>
    </div>

    <div>
      <div class="block text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1">
        MCP Endpoint URL
      </div>
      <div class="flex items-center gap-2">
        <code class="flex-1 rounded-lg bg-neutral-100 dark:bg-neutral-950 border border-neutral-200 dark:border-neutral-800 px-3 py-2 text-xs font-mono truncate text-neutral-800 dark:text-neutral-200">
          {mcpUrl}
        </code>
        <button
          type="button"
          onclick={() => void copyValue('url', mcpUrl)}
          class="shrink-0 inline-flex items-center gap-1 rounded-lg border border-neutral-300 dark:border-neutral-700 px-3 py-2 text-xs font-semibold hover:bg-neutral-50 dark:hover:bg-neutral-800"
        >
          {#if copiedId === 'url'}
            <Check size={14} class="text-green-600" />
            Copied
          {:else}
            <Copy size={14} />
            Copy
          {/if}
        </button>
      </div>
    </div>

    <form
      onsubmit={(event) => {
        event.preventDefault();
        void handleMintKey();
      }}
      class="flex gap-2"
    >
      <label for="new-key-name" class="sr-only">New API key name</label>
      <input
        id="new-key-name"
        type="text"
        bind:value={newKeyName}
        placeholder="Key name (e.g. Claude Code)"
        disabled={!online || minting}
        class="flex-1 rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm text-neutral-900 dark:text-neutral-100 focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
      />
      <button
        type="submit"
        disabled={!online || minting}
        class="shrink-0 inline-flex items-center gap-1.5 rounded-lg bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 px-3.5 py-2 text-xs font-semibold disabled:opacity-50"
      >
        <KeyRound size={14} />
        {minting ? 'Minting…' : 'Mint Key'}
      </button>
    </form>

    {#if mintedKey}
      <div class="rounded-xl border border-green-300 dark:border-green-800 bg-green-50 dark:bg-green-950/40 p-3.5 flex flex-col gap-2">
        <div class="text-xs font-semibold text-green-900 dark:text-green-200">
          New API key (shown once — copy it now!)
        </div>
        <div class="flex items-center gap-2">
          <code class="flex-1 text-xs font-mono break-all text-green-900 dark:text-green-100">
            {mintedKey}
          </code>
          <button
            type="button"
            onclick={() => void copyValue('minted', mintedKey ?? '')}
            class="shrink-0 inline-flex items-center gap-1 rounded-md bg-green-600 text-white px-2.5 py-1.5 text-xs font-semibold"
          >
            {#if copiedId === 'minted'}
              <Check size={13} />
              Copied!
            {:else}
              <Copy size={13} />
              Copy
            {/if}
          </button>
        </div>
      </div>
    {/if}

    {#if keysError}
      <div class="rounded-lg border border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 px-3 py-2 text-xs text-red-700 dark:text-red-300">
        {keysError}
      </div>
    {/if}

    {#if keysLoading}
      <div class="text-xs text-neutral-500 dark:text-neutral-400">Loading API keys…</div>
    {:else if keys.length > 0}
      <div class="divide-y divide-neutral-100 dark:divide-neutral-800 border border-neutral-200 dark:border-neutral-800 rounded-xl overflow-hidden">
        {#each keys as key (key.id)}
          <div class="px-3.5 py-2.5 flex items-center justify-between gap-2 text-xs">
            <div class="min-w-0">
              <div class="font-semibold text-neutral-800 dark:text-neutral-200 truncate">
                {key.name}
              </div>
              <div class="text-neutral-500 dark:text-neutral-400 font-mono truncate">
                {(key.prefix ?? 'mc_') + key.lookup}… &middot;{' '}
                {key.last_used_at
                  ? `used ${formatRelativeTime(key.last_used_at)}`
                  : 'never used'}
              </div>
            </div>
            <button
              type="button"
              onclick={() => void handleRevokeKey(key)}
              disabled={revokingId !== null}
              class="p-1.5 text-neutral-400 hover:text-red-600 disabled:opacity-50 shrink-0"
              title="Revoke key"
              aria-label={`Revoke ${key.name}`}
            >
              <Trash2 size={16} />
            </button>
          </div>
        {/each}
      </div>
    {:else if online}
      <div class="text-xs text-neutral-500 dark:text-neutral-400">No API keys yet.</div>
    {/if}

    <div>
      <div class="flex items-center justify-between mb-1">
        <span class="text-[11px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
          MCP Client Config Snippet
        </span>
        <button
          type="button"
          onclick={() => void copyValue('snippet', mcpConfig)}
          class="inline-flex items-center gap-1 text-xs font-medium text-green-600 dark:text-green-400 hover:underline"
        >
          {#if copiedId === 'snippet'}
            <Check size={13} />
            Copied JSON!
          {:else}
            <Copy size={13} />
            Copy JSON
          {/if}
        </button>
      </div>
      <pre class="rounded-xl bg-neutral-950 text-neutral-100 p-3 text-[11px] font-mono overflow-x-auto">{mcpConfig}</pre>
    </div>
  </section>

  <!-- Account -->
  <section class="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
    <div>
      <h2 class="text-base font-semibold flex items-center gap-2 text-neutral-900 dark:text-neutral-100">
        <ShieldCheck size={16} class="text-green-600" />
        Account
      </h2>
      <p class="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
        Signed in as <span class="font-medium">{user.username}</span>
      </p>
    </div>

    <form
      onsubmit={(event) => {
        event.preventDefault();
        void handleChangePassword();
      }}
      class="flex flex-col gap-2.5"
    >
      <div class="text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
        Change password
      </div>
      <label for="current-password" class="sr-only">Current password</label>
      <input
        id="current-password"
        type="password"
        bind:value={currentPassword}
        autocomplete="current-password"
        placeholder="Current password"
        disabled={passwordSaving}
        class="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm text-neutral-900 dark:text-neutral-100 focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
      />
      <label for="new-password" class="sr-only">New password</label>
      <input
        id="new-password"
        type="password"
        bind:value={newPassword}
        autocomplete="new-password"
        placeholder="New password"
        disabled={passwordSaving}
        class="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm text-neutral-900 dark:text-neutral-100 focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
      />
      <label for="confirm-password" class="sr-only">Confirm new password</label>
      <input
        id="confirm-password"
        type="password"
        bind:value={confirmPassword}
        autocomplete="new-password"
        placeholder="Confirm new password"
        disabled={passwordSaving}
        class="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm text-neutral-900 dark:text-neutral-100 focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
      />
      {#if passwordError}
        <div class="rounded-lg border border-red-200 dark:border-red-900 bg-red-50 dark:bg-red-950/30 px-3 py-2 text-xs text-red-700 dark:text-red-300">
          {passwordError}
        </div>
      {/if}
      {#if passwordMessage}
        <div class="text-xs text-green-600 dark:text-green-400">{passwordMessage}</div>
      {/if}
      <button
        type="submit"
        disabled={passwordSaving}
        class="inline-flex items-center justify-center gap-1.5 self-start rounded-lg bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 px-3.5 py-2 text-xs font-semibold disabled:opacity-50"
      >
        {passwordSaving ? 'Updating…' : 'Update password'}
      </button>
    </form>

    <div class="pt-3 border-t border-neutral-100 dark:border-neutral-800 flex flex-wrap items-center justify-between gap-3">
      {#if logoutError}
        <div class="text-xs text-red-600 dark:text-red-400">{logoutError}</div>
      {/if}
      <button
        type="button"
        onclick={() => void handleLogout()}
        disabled={signingOut}
        class="inline-flex items-center gap-1.5 rounded-lg text-xs font-semibold text-red-600 dark:text-red-400 px-3 py-2 hover:bg-red-50 dark:hover:bg-red-950/40 disabled:opacity-50"
      >
        <LogOut size={14} />
        {signingOut ? 'Signing out…' : `Sign out (${user.username})`}
      </button>
    </div>
  </section>
</div>
