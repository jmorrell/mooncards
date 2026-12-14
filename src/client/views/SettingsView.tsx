import { useEffect, useMemo, useState, type FormEvent } from 'react';
import {
  CloudDownload,
  RefreshCw,
  KeyRound,
  Copy,
  Check,
  Trash2,
  Sparkles,
  LogOut,
  Plane,
  Bot,
  Cpu,
  LockKeyhole,
} from 'lucide-react';
import { buildMcpConfig } from '../../shared/core.js';
import { api } from '../lib/api.js';
import { formatRelativeTime } from '../components/SyncBadge.js';
import type { ApiKeyInfo, CardStyle, DailyActivity, UserProfile } from '../../shared/core.js';

interface SettingsViewProps {
  user: UserProfile | null;
  cardCount: number;
  online: boolean;
  syncing: boolean;
  pendingCount: number;
  lastSyncedAt: string | null;
  activity: DailyActivity[];
  onSync: () => void;
  onUpdateProfile: (patch: { card_style?: CardStyle; speech_lang?: string }) => Promise<void>;
  onSeedStarterDeck: () => Promise<void>;
  onLogout: () => Promise<void>;
}

function extractKeys(payload: unknown): ApiKeyInfo[] {
  if (Array.isArray(payload)) return payload as ApiKeyInfo[];
  if (payload && typeof payload === 'object' && 'keys' in payload) {
    const keys = (payload as { keys?: unknown }).keys;
    if (Array.isArray(keys)) return keys as ApiKeyInfo[];
  }
  return [];
}

function extractMintedKey(payload: unknown): { secret: string | null; key: ApiKeyInfo | null } {
  if (!payload || typeof payload !== 'object') return { secret: null, key: null };
  const record = payload as Record<string, unknown>;
  const secret =
    typeof record.api_key === 'string'
      ? record.api_key
      : typeof record.secret === 'string'
        ? record.secret
        : typeof record.token === 'string'
          ? record.token
          : null;
  const key =
    record.key && typeof record.key === 'object' ? (record.key as ApiKeyInfo) : null;
  return { secret, key };
}

export function SettingsView({
  user,
  cardCount,
  online,
  syncing,
  pendingCount,
  lastSyncedAt,
  activity,
  onSync,
  onUpdateProfile,
  onSeedStarterDeck,
  onLogout,
}: SettingsViewProps) {
  const [keys, setKeys] = useState<ApiKeyInfo[]>([]);
  const [newKeyName, setNewKeyName] = useState('Claude / MCP Agent');
  const [freshSecret, setFreshSecret] = useState<string | null>(null);
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const [seeding, setSeeding] = useState(false);
  const [seedMsg, setSeedMsg] = useState('');
  const [keyError, setKeyError] = useState('');

  const [currentPw, setCurrentPw] = useState('');
  const [newPw, setNewPw] = useState('');
  const [confirmPw, setConfirmPw] = useState('');
  const [pwLoading, setPwLoading] = useState(false);
  const [pwError, setPwError] = useState('');
  const [pwMsg, setPwMsg] = useState('');

  const mcpUrl = `${window.location.origin}/mcp`;

  useEffect(() => {
    if (!online) return;
    api
      .listKeys()
      .then((res) => setKeys(extractKeys(res)))
      .catch(() => {});
  }, [online]);

  const copyText = async (id: string, value: string) => {
    try {
      await navigator.clipboard.writeText(value);
      setCopiedId(id);
      setTimeout(() => setCopiedId((prev) => (prev === id ? null : prev)), 2000);
    } catch {
      // Clipboard access may be unavailable in some embedded browsers.
    }
  };

  const handleCreateKey = async (e: FormEvent) => {
    e.preventDefault();
    setKeyError('');
    try {
      const res: unknown = await api.mintKey(newKeyName.trim() || 'MCP Agent');
      const { secret, key } = extractMintedKey(res);
      if (secret) setFreshSecret(secret);
      if (key) setKeys((prev) => [key, ...prev]);
      else {
        const refreshed = await api.listKeys();
        setKeys(extractKeys(refreshed));
      }
      setNewKeyName('');
    } catch (err) {
      setKeyError(err instanceof Error ? err.message : 'Could not create API key');
    }
  };

  const handleRevokeKey = async (id: number) => {
    if (!confirm('Revoke this API key? Any MCP client using it will stop working.')) return;
    setKeyError('');
    try {
      await api.revokeKey(id);
      setKeys((prev) => prev.filter((k) => k.id !== id));
    } catch (err) {
      setKeyError(err instanceof Error ? err.message : 'Could not revoke API key');
    }
  };

  const handleChangePassword = async (e: FormEvent) => {
    e.preventDefault();
    setPwError('');
    setPwMsg('');
    if (newPw !== confirmPw) {
      setPwError('New passwords do not match.');
      return;
    }
    setPwLoading(true);
    try {
      await api.changePassword(currentPw, newPw);
      setCurrentPw('');
      setNewPw('');
      setConfirmPw('');
      setPwMsg('Password updated.');
    } catch (err) {
      setPwError(err instanceof Error ? err.message : 'Could not update password');
    } finally {
      setPwLoading(false);
    }
  };

  const tokenPlaceholder = freshSecret || 'YOUR_API_KEY_HERE';
  const mcpSnippet = useMemo(
    () => buildMcpConfig(window.location.origin, tokenPlaceholder),
    [tokenPlaceholder],
  );

  // Build last 42 days (6 weeks) heatmap
  const heatmapDays = useMemo(() => {
    const map = new Map(activity.map((a) => [a.date, a.count]));
    const out: Array<{ date: string; count: number }> = [];
    for (let i = 41; i >= 0; i--) {
      const d = new Date(Date.now() - i * 86_400_000).toISOString().slice(0, 10);
      out.push({ date: d, count: map.get(d) || 0 });
    }
    return out;
  }, [activity]);

  const totalRecentReviews = useMemo(
    () => activity.reduce((sum, a) => sum + a.count, 0),
    [activity],
  );

  return (
    <div className="w-full max-w-2xl mx-auto px-4 py-6 pb-24 sm:pb-12 flex flex-col gap-6">
      {/* Offline & Airplane Mode Card */}
      <section className="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
        <div className="flex items-start justify-between gap-3">
          <div>
            <h2 className="text-base font-semibold flex items-center gap-2">
              <Plane className="size-4 text-green-600" />
              Offline &amp; Airplane Mode Sync
            </h2>
            <p className="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
              All cards and the FSRS scheduler run locally in IndexedDB via MoonBit Core. Tap sync
              before your flight so every card is downloaded to your device.
            </p>
          </div>
          <span className="shrink-0 inline-flex items-center gap-1 rounded-full border border-neutral-200 dark:border-neutral-700 px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
            <Cpu className="size-3" />
            MoonBit Core
          </span>
        </div>

        <div className="grid grid-cols-3 gap-2.5 text-center">
          <div className="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
            <div className="text-xl font-bold tabular-nums">{cardCount}</div>
            <div className="text-[11px] text-neutral-500">Cached cards</div>
          </div>
          <div className="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
            <div className="text-xl font-bold tabular-nums">{pendingCount}</div>
            <div className="text-[11px] text-neutral-500">Queued changes</div>
          </div>
          <div className="rounded-xl bg-neutral-50 dark:bg-neutral-800/70 p-3">
            <div className="text-sm font-semibold mt-1">{formatRelativeTime(lastSyncedAt)}</div>
            <div className="text-[11px] text-neutral-500">Last sync</div>
          </div>
        </div>

        <button
          type="button"
          onClick={onSync}
          disabled={!online || syncing}
          className="w-full inline-flex items-center justify-center gap-2 rounded-xl bg-green-600 hover:bg-green-700 text-white py-3 text-sm font-semibold disabled:opacity-50"
        >
          {syncing ? <RefreshCw className="size-4 animate-spin" /> : <CloudDownload className="size-4" />}
          {!online
            ? 'Currently offline — changes will sync when back online'
            : syncing
              ? 'Syncing with Cloudflare D1…'
              : 'Download & Sync All Cards Now'}
        </button>
      </section>

      {/* MCP Server & API Keys */}
      <section className="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
        <div className="flex items-start justify-between gap-3">
          <div>
            <h2 className="text-base font-semibold flex items-center gap-2">
              <Bot className="size-4 text-green-600" />
              MCP API for LLM Agents
            </h2>
            <p className="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
              Connect Claude, Cursor, or Antigravity to create, edit, tag, and inspect your
              flashcards over Streamable HTTP MCP.
            </p>
          </div>
          <span className="shrink-0 inline-flex items-center gap-1 rounded-full border border-neutral-200 dark:border-neutral-700 px-2 py-0.5 text-[10px] font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400">
            <Cpu className="size-3" />
            MoonBit Core
          </span>
        </div>

        <div>
          <label className="block text-[11px] font-semibold uppercase tracking-wider text-neutral-500 mb-1">
            MCP Endpoint URL
          </label>
          <div className="flex items-center gap-2">
            <code className="flex-1 rounded-lg bg-neutral-100 dark:bg-neutral-950 border border-neutral-200 dark:border-neutral-800 px-3 py-2 text-xs font-mono truncate">
              {mcpUrl}
            </code>
            <button
              type="button"
              onClick={() => copyText('url', mcpUrl)}
              className="shrink-0 inline-flex items-center gap-1 rounded-lg border border-neutral-300 dark:border-neutral-700 px-3 py-2 text-xs font-semibold hover:bg-neutral-50 dark:hover:bg-neutral-800"
            >
              {copiedId === 'url' ? <Check className="size-3.5 text-green-600" /> : <Copy className="size-3.5" />}
              {copiedId === 'url' ? 'Copied' : 'Copy'}
            </button>
          </div>
        </div>

        {/* Create new API key */}
        <form onSubmit={handleCreateKey} className="flex gap-2">
          <input
            type="text"
            value={newKeyName}
            onChange={(e) => setNewKeyName(e.target.value)}
            placeholder="Key name (e.g. Claude Code)"
            disabled={!online}
            className="flex-1 rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
          />
          <button
            type="submit"
            disabled={!online}
            className="shrink-0 inline-flex items-center gap-1.5 rounded-lg bg-neutral-900 dark:bg-neutral-100 text-white dark:text-neutral-900 px-3.5 py-2 text-xs font-semibold disabled:opacity-50"
          >
            <KeyRound className="size-3.5" />
            Mint Key
          </button>
        </form>

        {keyError && (
          <div className="text-xs text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/40 border border-red-200 dark:border-red-900 rounded-lg px-3 py-2">
            {keyError}
          </div>
        )}

        {freshSecret && (
          <div className="rounded-xl border border-green-300 dark:border-green-800 bg-green-50 dark:bg-green-950/40 p-3.5 flex flex-col gap-2">
            <div className="text-xs font-semibold text-green-900 dark:text-green-200">
              New API key (shown once — copy it now!)
            </div>
            <div className="flex items-center gap-2">
              <code className="flex-1 text-xs font-mono break-all text-green-900 dark:text-green-100">
                {freshSecret}
              </code>
              <button
                type="button"
                onClick={() => copyText('secret', freshSecret)}
                className="shrink-0 rounded-md bg-green-600 text-white px-2.5 py-1.5 text-xs font-semibold"
              >
                {copiedId === 'secret' ? 'Copied!' : 'Copy'}
              </button>
            </div>
          </div>
        )}

        {/* Existing keys */}
        {keys.length > 0 && (
          <div className="divide-y divide-neutral-100 dark:divide-neutral-800 border border-neutral-200 dark:border-neutral-800 rounded-xl overflow-hidden">
            {keys.map((k) => (
              <div key={k.id} className="px-3.5 py-2.5 flex items-center justify-between gap-2 text-xs">
                <div className="min-w-0">
                  <div className="font-semibold text-neutral-800 dark:text-neutral-200 truncate">
                    {k.name}
                  </div>
                  <div className="text-neutral-500 font-mono">
                    {k.prefix ? `${k.prefix}${k.lookup}` : `mc_${k.lookup}`}… &middot;{' '}
                    {k.last_used_at ? `used ${formatRelativeTime(k.last_used_at)}` : 'never used'}
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => handleRevokeKey(k.id)}
                  className="p-1.5 text-neutral-400 hover:text-red-600"
                  title="Revoke key"
                >
                  <Trash2 className="size-4" />
                </button>
              </div>
            ))}
          </div>
        )}

        {/* Ready-to-paste MCP client snippet */}
        <div>
          <div className="flex items-center justify-between mb-1">
            <span className="text-[11px] font-semibold uppercase tracking-wider text-neutral-500">
              MCP Client Config Snippet
            </span>
            <button
              type="button"
              onClick={() => copyText('snippet', mcpSnippet)}
              className="text-xs font-medium text-green-600 dark:text-green-400 hover:underline"
            >
              {copiedId === 'snippet' ? 'Copied JSON!' : 'Copy JSON'}
            </button>
          </div>
          <pre className="rounded-xl bg-neutral-950 text-neutral-100 p-3 text-[11px] font-mono overflow-x-auto">
            {mcpSnippet}
          </pre>
        </div>
      </section>

      {/* Study Activity */}
      <section className="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-3">
        <div className="flex items-center justify-between">
          <h2 className="text-base font-semibold">Recent Activity</h2>
          <span className="text-xs text-neutral-500 tabular-nums">
            {totalRecentReviews} reviews (last 90d)
          </span>
        </div>
        <div className="grid grid-cols-14 gap-1">
          {heatmapDays.map((d) => {
            const tone =
              d.count === 0
                ? 'bg-neutral-100 dark:bg-neutral-800'
                : d.count < 5
                  ? 'bg-green-200 dark:bg-green-900'
                  : d.count < 15
                    ? 'bg-green-400 dark:bg-green-700'
                    : 'bg-green-600 dark:bg-green-500';
            return (
              <div
                key={d.date}
                title={`${d.date}: ${d.count} reviews`}
                className={`aspect-square rounded-[3px] ${tone}`}
              />
            );
          })}
        </div>
      </section>

      {/* Change Password */}
      <section className="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-3">
        <div>
          <h2 className="text-base font-semibold flex items-center gap-2">
            <LockKeyhole className="size-4 text-green-600" />
            Change Password
          </h2>
          <p className="text-xs text-neutral-500 dark:text-neutral-400 mt-1">
            Update the password for {user?.username ?? 'your account'}.
          </p>
        </div>
        <form onSubmit={handleChangePassword} className="flex flex-col gap-2.5">
          {pwError && (
            <div className="text-xs text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/40 border border-red-200 dark:border-red-900 rounded-lg px-3 py-2">
              {pwError}
            </div>
          )}
          {pwMsg && (
            <div className="text-xs text-green-700 dark:text-green-400 bg-green-50 dark:bg-green-950/40 border border-green-200 dark:border-green-900 rounded-lg px-3 py-2">
              {pwMsg}
            </div>
          )}
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
            <input
              type="password"
              value={currentPw}
              onChange={(e) => setCurrentPw(e.target.value)}
              placeholder="Current password"
              autoComplete="current-password"
              required
              disabled={!online}
              className="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
            />
            <input
              type="password"
              value={newPw}
              onChange={(e) => setNewPw(e.target.value)}
              placeholder="New password"
              autoComplete="new-password"
              required
              minLength={6}
              disabled={!online}
              className="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
            />
            <input
              type="password"
              value={confirmPw}
              onChange={(e) => setConfirmPw(e.target.value)}
              placeholder="Confirm new"
              autoComplete="new-password"
              required
              minLength={6}
              disabled={!online}
              className="rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-green-500/50 disabled:opacity-50"
            />
          </div>
          <div className="flex justify-end">
            <button
              type="submit"
              disabled={!online || pwLoading}
              className="inline-flex items-center gap-1.5 rounded-lg border border-neutral-300 dark:border-neutral-700 px-3 py-2 text-xs font-semibold hover:bg-neutral-50 dark:hover:bg-neutral-800 disabled:opacity-50"
            >
              {pwLoading ? 'Updating…' : 'Update password'}
            </button>
          </div>
        </form>
      </section>

      {/* Preferences & Starter Pack */}
      <section className="rounded-2xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-5 flex flex-col gap-4">
        <h2 className="text-base font-semibold">Preferences</h2>

        <div className="flex items-center justify-between gap-4">
          <div>
            <div className="text-sm font-medium">Card font</div>
            <div className="text-xs text-neutral-500">Typography used while studying</div>
          </div>
          <div className="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-700 overflow-hidden text-xs font-medium">
            {(['sans', 'serif', 'mono'] as CardStyle[]).map((style) => (
              <button
                key={style}
                type="button"
                onClick={() => onUpdateProfile({ card_style: style })}
                className={`px-3 py-1.5 capitalize ${
                  (user?.card_style || 'sans') === style
                    ? 'bg-neutral-900 text-white dark:bg-neutral-100 dark:text-neutral-900'
                    : 'text-neutral-600 dark:text-neutral-400'
                }`}
              >
                {style}
              </button>
            ))}
          </div>
        </div>

        <div className="pt-2 border-t border-neutral-100 dark:border-neutral-800 flex flex-wrap items-center justify-between gap-3">
          <button
            type="button"
            disabled={!online || seeding}
            onClick={async () => {
              setSeeding(true);
              setSeedMsg('');
              try {
                await onSeedStarterDeck();
                setSeedMsg('Starter deck loaded!');
              } finally {
                setSeeding(false);
              }
            }}
            className="inline-flex items-center gap-1.5 rounded-lg border border-neutral-300 dark:border-neutral-700 px-3 py-2 text-xs font-semibold hover:bg-neutral-50 dark:hover:bg-neutral-800 disabled:opacity-50"
          >
            <Sparkles className="size-3.5 text-green-600" />
            {seeding ? 'Loading…' : 'Load Mexican Spanish starter pack'}
          </button>

          <button
            type="button"
            onClick={onLogout}
            className="inline-flex items-center gap-1.5 rounded-lg text-xs font-semibold text-red-600 dark:text-red-400 px-3 py-2 hover:bg-red-50 dark:hover:bg-red-950/40"
          >
            <LogOut className="size-3.5" />
            Sign out ({user?.username})
          </button>
        </div>
        {seedMsg && <div className="text-xs text-green-600 dark:text-green-400">{seedMsg}</div>}
      </section>
    </div>
  );
}
