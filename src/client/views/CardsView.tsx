import { useMemo, useState, type ChangeEvent } from 'react';
import {
  Search,
  LayoutGrid,
  Table as TableIcon,
  FolderTree,
  Flag,
  Plus,
  Download,
  Upload,
  Trash2,
  CheckSquare,
  Square,
  Copy,
  Check,
} from 'lucide-react';
import {
  cardBucket,
  computeTagSummaries,
  searchFilterCards,
  type CardRecord,
  type CardStyle,
} from '../../shared/core.js';
import { AskCardButton } from '../components/CardChatSheet.js';
import { CardContent } from '../components/CardContent.js';
import { copyCardToClipboard } from '../lib/clipboard.js';

interface ImportItem {
  front: string;
  back: string;
  tags: string[];
  context: string | null;
}

interface CardsViewProps {
  cards: CardRecord[];
  cardStyle: CardStyle;
  onEditCard: (card: CardRecord) => void;
  onAskCard: (card: CardRecord) => void;
  onNewCard: () => void;
  onToggleFlag: (card: CardRecord) => void;
  onDeleteCard: (uuid: string) => Promise<void>;
  onBulkDeleteCards: (uuids: string[]) => Promise<void>;
  onImportCards: (items: ImportItem[]) => Promise<void>;
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export function CardsView({
  cards,
  cardStyle,
  onEditCard,
  onAskCard,
  onNewCard,
  onToggleFlag,
  onDeleteCard,
  onBulkDeleteCards,
  onImportCards,
}: CardsViewProps) {
  const [query, setQuery] = useState('');
  const [viewMode, setViewMode] = useState<'cards' | 'grouped' | 'table'>('cards');
  const [importing, setImporting] = useState(false);
  const [selecting, setSelecting] = useState(false);
  const [selectedUuids, setSelectedUuids] = useState<Set<string>>(new Set());
  const [copiedUuid, setCopiedUuid] = useState<string | null>(null);

  const handleCopyCard = async (card: CardRecord) => {
    const ok: unknown = await copyCardToClipboard(card);
    if (ok !== false) {
      setCopiedUuid(card.uuid);
      setTimeout(() => setCopiedUuid((prev) => (prev === card.uuid ? null : prev)), 1500);
    }
  };

  const allTags = useMemo(() => {
    const summaries = computeTagSummaries(cards, Date.now(), false);
    return [...summaries].sort((a, b) => b.total - a.total || a.name.localeCompare(b.name));
  }, [cards]);

  const filtered = useMemo(
    () => searchFilterCards(cards, query, Date.now()),
    [cards, query],
  );

  const groupedByTag = useMemo(() => {
    const groups = new Map<string, CardRecord[]>();
    const untagged: CardRecord[] = [];
    for (const c of filtered) {
      if (c.tags.length === 0) {
        untagged.push(c);
      } else {
        for (const t of c.tags) {
          const list = groups.get(t) || [];
          list.push(c);
          groups.set(t, list);
        }
      }
    }
    const sorted = [...groups.entries()].sort((a, b) => a[0].localeCompare(b[0]));
    if (untagged.length > 0) sorted.push(['untagged', untagged]);
    return sorted;
  }, [filtered]);

  const toggleSelect = (uuid: string) => {
    setSelectedUuids((prev) => {
      const next = new Set(prev);
      if (next.has(uuid)) next.delete(uuid);
      else next.add(uuid);
      return next;
    });
  };

  const exitSelectMode = () => {
    setSelecting(false);
    setSelectedUuids(new Set());
  };

  const handleBulkDelete = async () => {
    const uuids = [...selectedUuids];
    if (uuids.length === 0) return;
    if (!confirm(`Delete ${uuids.length} selected card${uuids.length === 1 ? '' : 's'}?`)) return;
    await onBulkDeleteCards(uuids);
    exitSelectMode();
  };

  const handleSingleDelete = async (card: CardRecord) => {
    if (!confirm('Delete this card?')) return;
    await onDeleteCard(card.uuid);
  };

  const handleExport = () => {
    const blob = new Blob([JSON.stringify(cards, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `mooncards-backup-${new Date().toISOString().slice(0, 10)}.json`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const handleImportFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    setImporting(true);
    try {
      const text = await file.text();
      const parsed: unknown = JSON.parse(text);
      const list: unknown[] = Array.isArray(parsed)
        ? parsed
        : parsed &&
            typeof parsed === 'object' &&
            'cards' in parsed &&
            Array.isArray(parsed.cards)
          ? parsed.cards
          : [];
      const valid: ImportItem[] = [];
      for (const item of list) {
        if (!item || typeof item !== 'object') continue;
        const record = item as Record<string, unknown>;
        if (typeof record.front !== 'string' || typeof record.back !== 'string') continue;
        if (
          record.context !== undefined &&
          record.context !== null &&
          typeof record.context !== 'string'
        ) {
          continue;
        }
        const tags = Array.isArray(record.tags)
          ? record.tags.filter((tag): tag is string => typeof tag === 'string')
          : [];
        valid.push({
          front: record.front,
          back: record.back,
          tags,
          context: typeof record.context === 'string' ? record.context : null,
        });
      }
      if (valid.length > 0) {
        await onImportCards(valid);
      }
    } catch {
      alert('Could not parse JSON file. Expected an array of { front, back, tags }.');
    } finally {
      setImporting(false);
      e.target.value = '';
    }
  };

  const renderCardTile = (card: CardRecord) => {
    const bucket = cardBucket(card, Date.now());
    const isSelected = selectedUuids.has(card.uuid);
    return (
      <div
        key={card.uuid}
        onClick={() => (selecting ? toggleSelect(card.uuid) : onEditCard(card))}
        className={`group rounded-xl border p-4 flex flex-col gap-3 cursor-pointer transition-colors ${
          isSelected
            ? 'border-red-500 bg-red-50/40 dark:bg-red-950/20'
            : 'border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 hover:border-neutral-400 dark:hover:border-neutral-600'
        }`}
      >
        <div className="flex items-start justify-between gap-2">
          {selecting && (
            <span className="mt-0.5 text-neutral-500 shrink-0">
              {isSelected ? (
                <CheckSquare className="size-4 text-red-600" />
              ) : (
                <Square className="size-4" />
              )}
            </span>
          )}
          <div className="min-w-0 flex-1">
            <CardContent
              content={card.front}
              cardStyle={cardStyle}
              className="text-base font-medium text-neutral-900 dark:text-neutral-100 line-clamp-3"
            />
          </div>
          {!selecting && (
            <div className="flex items-center gap-0.5 shrink-0">
              <AskCardButton onClick={() => onAskCard(card)} />
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  handleCopyCard(card);
                }}
                title="Copy card for LLM"
                className={`p-1 rounded ${
                  copiedUuid === card.uuid
                    ? 'text-green-600 dark:text-green-400'
                    : 'text-neutral-300 dark:text-neutral-700 hover:text-neutral-600 dark:hover:text-neutral-300'
                }`}
              >
                {copiedUuid === card.uuid ? (
                  <Check className="size-3.5" />
                ) : (
                  <Copy className="size-3.5" />
                )}
              </button>
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  onToggleFlag(card);
                }}
                title={card.flagged ? 'Unflag' : 'Flag'}
                className={`p-1 rounded ${
                  card.flagged
                    ? 'text-orange-500'
                    : 'text-neutral-300 dark:text-neutral-700 hover:text-neutral-500'
                }`}
              >
                <Flag className={`size-3.5 ${card.flagged ? 'fill-current' : ''}`} />
              </button>
              <button
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  handleSingleDelete(card);
                }}
                title="Delete card"
                className="p-1 rounded text-neutral-300 dark:text-neutral-700 hover:text-red-600 dark:hover:text-red-400"
              >
                <Trash2 className="size-3.5" />
              </button>
            </div>
          )}
        </div>

        <div className="border-t border-neutral-100 dark:border-neutral-800 pt-2.5 flex-1">
          <CardContent
            content={card.back}
            cardStyle={cardStyle}
            className="text-sm text-neutral-600 dark:text-neutral-400 line-clamp-4"
          />
        </div>

        <div className="flex items-center justify-between gap-2 pt-1">
          <div className="flex flex-wrap gap-1 min-w-0">
            {card.tags.map((t) => (
              <span
                key={t}
                className="text-[11px] px-1.5 py-0.5 rounded bg-neutral-100 dark:bg-neutral-800 text-neutral-600 dark:text-neutral-400"
              >
                #{t}
              </span>
            ))}
          </div>
          <span
            className={`shrink-0 text-[10px] font-semibold uppercase tracking-wider px-1.5 py-0.5 rounded ${
              bucket === 'due'
                ? 'bg-amber-100 text-amber-800 dark:bg-amber-950 dark:text-amber-300'
                : bucket === 'new'
                  ? 'bg-sky-100 text-sky-800 dark:bg-sky-950 dark:text-sky-300'
                  : 'bg-neutral-100 text-neutral-500 dark:bg-neutral-800 dark:text-neutral-400'
            }`}
          >
            {bucket}
          </span>
        </div>
      </div>
    );
  };

  return (
    <div className="w-full max-w-5xl mx-auto px-4 py-5 pb-24 sm:pb-12 flex flex-col gap-4">
      {/* Search & Controls */}
      <div className="flex flex-col sm:flex-row gap-2.5">
        <div className="relative flex-1">
          <Search className="size-4 text-neutral-400 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search text, #tag, is:flagged, is:due, is:new…"
            className="w-full rounded-xl border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-900 pl-9 pr-3 py-2.5 text-sm focus:outline-none focus:ring-2 focus:ring-green-500/50"
          />
        </div>

        <div className="flex items-center gap-2 flex-wrap">
          <div className="inline-flex rounded-lg border border-neutral-200 dark:border-neutral-800 p-0.5 bg-neutral-50 dark:bg-neutral-900">
            <button
              type="button"
              onClick={() => setViewMode('cards')}
              aria-label="Cards view"
              title="Grid view"
              className={`p-1.5 rounded-md ${
                viewMode === 'cards'
                  ? 'bg-white dark:bg-neutral-800 shadow-xs text-neutral-900 dark:text-white'
                  : 'text-neutral-500'
              }`}
            >
              <LayoutGrid className="size-4" />
            </button>
            <button
              type="button"
              onClick={() => setViewMode('grouped')}
              aria-label="Group by tag"
              title="Group by tag"
              className={`p-1.5 rounded-md ${
                viewMode === 'grouped'
                  ? 'bg-white dark:bg-neutral-800 shadow-xs text-neutral-900 dark:text-white'
                  : 'text-neutral-500'
              }`}
            >
              <FolderTree className="size-4" />
            </button>
            <button
              type="button"
              onClick={() => setViewMode('table')}
              aria-label="Table view"
              title="Table view"
              className={`p-1.5 rounded-md ${
                viewMode === 'table'
                  ? 'bg-white dark:bg-neutral-800 shadow-xs text-neutral-900 dark:text-white'
                  : 'text-neutral-500'
              }`}
            >
              <TableIcon className="size-4" />
            </button>
          </div>

          <button
            type="button"
            onClick={() => (selecting ? exitSelectMode() : setSelecting(true))}
            className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-2 text-xs font-medium ${
              selecting
                ? 'border-neutral-900 bg-neutral-900 text-white dark:border-neutral-100 dark:bg-neutral-100 dark:text-neutral-900'
                : 'border-neutral-200 dark:border-neutral-800 text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900'
            }`}
          >
            <CheckSquare className="size-3.5" />
            {selecting ? 'Done' : 'Select'}
          </button>

          <button
            type="button"
            onClick={handleExport}
            title="Export JSON backup"
            className="inline-flex items-center gap-1.5 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3 py-2 text-xs font-medium text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900"
          >
            <Download className="size-3.5" />
            <span className="hidden sm:inline">Export</span>
          </button>

          <label className="inline-flex items-center gap-1.5 rounded-lg border border-neutral-200 dark:border-neutral-800 px-3 py-2 text-xs font-medium text-neutral-700 dark:text-neutral-300 hover:bg-neutral-50 dark:hover:bg-neutral-900 cursor-pointer">
            <Upload className="size-3.5" />
            <span className="hidden sm:inline">{importing ? 'Importing…' : 'Import'}</span>
            <input
              type="file"
              accept="application/json"
              onChange={handleImportFile}
              className="hidden"
            />
          </label>

          <button
            type="button"
            onClick={onNewCard}
            className="inline-flex items-center gap-1.5 rounded-lg bg-green-600 hover:bg-green-700 text-white px-3.5 py-2 text-xs font-semibold"
          >
            <Plus className="size-3.5" />
            New
          </button>
        </div>
      </div>

      {/* Bulk selection bar */}
      {selecting && (
        <div className="rounded-xl border border-neutral-200 dark:border-neutral-800 bg-neutral-50 dark:bg-neutral-900 px-3.5 py-2.5 flex items-center justify-between gap-2">
          <div className="flex items-center gap-3 text-xs">
            <span className="font-semibold tabular-nums">{selectedUuids.size} selected</span>
            <button
              type="button"
              onClick={() => setSelectedUuids(new Set(filtered.map((c) => c.uuid)))}
              className="text-neutral-600 dark:text-neutral-300 hover:underline"
            >
              Select all ({filtered.length})
            </button>
            {selectedUuids.size > 0 && (
              <button
                type="button"
                onClick={() => setSelectedUuids(new Set())}
                className="text-neutral-500 hover:underline"
              >
                Clear
              </button>
            )}
          </div>
          <button
            type="button"
            disabled={selectedUuids.size === 0}
            onClick={handleBulkDelete}
            className="inline-flex items-center gap-1.5 rounded-lg bg-red-600 hover:bg-red-700 text-white px-3 py-1.5 text-xs font-semibold disabled:opacity-40"
          >
            <Trash2 className="size-3.5" />
            Delete selected
          </button>
        </div>
      )}

      {/* Quick filter pills */}
      <div className="flex flex-wrap items-center gap-1.5">
        <span className="text-xs text-neutral-500 mr-1 tabular-nums">
          {filtered.length} of {cards.length}
        </span>
        {['is:due', 'is:new', 'is:flagged'].map((tok) => {
          const active = query.toLowerCase().includes(tok);
          return (
            <button
              key={tok}
              type="button"
              onClick={() =>
                setQuery((q) =>
                  active
                    ? q.replace(new RegExp(`\\b${escapeRegExp(tok)}\\b`, 'ig'), '').trim()
                    : `${q} ${tok}`.trim(),
                )
              }
              className={`rounded-full px-2.5 py-0.5 text-xs font-medium border ${
                active
                  ? 'bg-neutral-900 text-white border-neutral-900 dark:bg-neutral-100 dark:text-neutral-900'
                  : 'border-neutral-200 dark:border-neutral-800 text-neutral-600 dark:text-neutral-400'
              }`}
            >
              {tok}
            </button>
          );
        })}
        {allTags.slice(0, 12).map((tag) => {
          const tok = `#${tag.name}`;
          const active = query.toLowerCase().includes(tok);
          return (
            <button
              key={tag.name}
              type="button"
              onClick={() =>
                setQuery((q) =>
                  active
                    ? q.replace(new RegExp(`#${escapeRegExp(tag.name)}\\b`, 'ig'), '').trim()
                    : `${q} ${tok}`.trim(),
                )
              }
              className={`rounded-full px-2.5 py-0.5 text-xs font-medium border ${
                active
                  ? 'bg-green-600 text-white border-green-600'
                  : 'border-neutral-200 dark:border-neutral-800 text-neutral-600 dark:text-neutral-400'
              }`}
            >
              #{tag.name} <span className="opacity-65">{tag.total}</span>
            </button>
          );
        })}
      </div>

      {/* Empty state */}
      {filtered.length === 0 ? (
        <div className="rounded-xl border border-dashed border-neutral-300 dark:border-neutral-800 p-10 text-center text-sm text-neutral-500">
          No matching cards.
        </div>
      ) : viewMode === 'cards' ? (
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3.5">
          {filtered.map(renderCardTile)}
        </div>
      ) : viewMode === 'grouped' ? (
        <div className="flex flex-col gap-6">
          {groupedByTag.map(([tagName, tagCards]) => (
            <section key={tagName} className="flex flex-col gap-3">
              <div className="flex items-center justify-between border-b border-neutral-200 dark:border-neutral-800 pb-2">
                <h3 className="text-sm font-semibold text-neutral-800 dark:text-neutral-200">
                  {tagName === 'untagged' ? 'Untagged' : `#${tagName}`}
                </h3>
                <span className="text-xs text-neutral-500 tabular-nums">
                  {tagCards.length} card{tagCards.length === 1 ? '' : 's'}
                </span>
              </div>
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3.5">
                {tagCards.map(renderCardTile)}
              </div>
            </section>
          ))}
        </div>
      ) : (
        <div className="rounded-xl border border-neutral-200 dark:border-neutral-800 overflow-x-auto bg-white dark:bg-neutral-900">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-neutral-200 dark:border-neutral-800 text-left text-xs uppercase tracking-wider text-neutral-500">
                {selecting && <th className="py-2.5 pl-3 w-8" />}
                <th className="py-2.5 px-3">Front</th>
                <th className="py-2.5 px-3">Back</th>
                <th className="py-2.5 px-3 hidden sm:table-cell">Tags</th>
                <th className="py-2.5 px-3 text-right">Status</th>
                {!selecting && <th className="py-2.5 pr-3 w-8" />}
              </tr>
            </thead>
            <tbody className="divide-y divide-neutral-100 dark:divide-neutral-800">
              {filtered.map((card) => {
                const bucket = cardBucket(card, Date.now());
                const isSelected = selectedUuids.has(card.uuid);
                return (
                  <tr
                    key={card.uuid}
                    onClick={() => (selecting ? toggleSelect(card.uuid) : onEditCard(card))}
                    className={`cursor-pointer ${
                      isSelected
                        ? 'bg-red-50/50 dark:bg-red-950/20'
                        : 'hover:bg-neutral-50 dark:hover:bg-neutral-800/50'
                    }`}
                  >
                    {selecting && (
                      <td className="py-2.5 pl-3">
                        {isSelected ? (
                          <CheckSquare className="size-4 text-red-600" />
                        ) : (
                          <Square className="size-4 text-neutral-400" />
                        )}
                      </td>
                    )}
                    <td className="py-2.5 px-3 font-medium max-w-[200px] truncate">{card.front}</td>
                    <td className="py-2.5 px-3 text-neutral-600 dark:text-neutral-400 max-w-[260px] truncate">
                      {card.back}
                    </td>
                    <td className="py-2.5 px-3 hidden sm:table-cell">
                      <div className="flex flex-wrap gap-1">
                        {card.tags.map((t) => (
                          <span
                            key={t}
                            className="text-[11px] px-1.5 py-0.5 rounded bg-neutral-100 dark:bg-neutral-800 text-neutral-600 dark:text-neutral-400"
                          >
                            #{t}
                          </span>
                        ))}
                      </div>
                    </td>
                    <td className="py-2.5 px-3 text-right text-xs text-neutral-500 capitalize">
                      {bucket}
                    </td>
                    {!selecting && (
                      <td className="py-2.5 pr-3 text-right">
                        <div className="inline-flex items-center gap-0.5">
                          <AskCardButton onClick={() => onAskCard(card)} />
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleCopyCard(card);
                            }}
                            title="Copy card for LLM"
                            className={`p-1 rounded ${
                              copiedUuid === card.uuid
                                ? 'text-green-600 dark:text-green-400'
                                : 'text-neutral-300 dark:text-neutral-700 hover:text-neutral-600 dark:hover:text-neutral-300'
                            }`}
                          >
                            {copiedUuid === card.uuid ? (
                              <Check className="size-3.5" />
                            ) : (
                              <Copy className="size-3.5" />
                            )}
                          </button>
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleSingleDelete(card);
                            }}
                            title="Delete card"
                            className="p-1 rounded text-neutral-300 dark:text-neutral-700 hover:text-red-600 dark:hover:text-red-400"
                          >
                            <Trash2 className="size-3.5" />
                          </button>
                        </div>
                      </td>
                    )}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
