import { useEffect, useState, type FormEvent } from 'react';
import { X, Eye, PenLine, Trash2, ChevronRight } from 'lucide-react';
import { CardContent } from './CardContent.js';
import { AskCardButton } from './CardChatSheet.js';
import {
  normalizeContext,
  normalizeTags,
  normalizeTagsCsv,
  type CardRecord,
  type CardStyle,
} from '../../shared/core.js';

export interface CardFields {
  front: string;
  back: string;
  context?: string | null;
  tags: string[];
  flagged: boolean;
}

interface CardEditModalProps {
  open: boolean;
  card?: CardRecord | null;
  allTags: string[];
  cardStyle: CardStyle;
  onClose: () => void;
  onSave: (data: CardFields) => Promise<void>;
  onAskCard: (card: CardRecord) => void;
  onDelete?: () => Promise<void>;
}

export function CardEditModal({
  open,
  card,
  allTags,
  cardStyle,
  onClose,
  onSave,
  onAskCard,
  onDelete,
}: CardEditModalProps) {
  const [front, setFront] = useState('');
  const [back, setBack] = useState('');
  const [context, setContext] = useState('');
  const [tags, setTags] = useState<string[]>([]);
  const [tagDraft, setTagDraft] = useState('');
  const [flagged, setFlagged] = useState(false);
  const [preview, setPreview] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    if (!open) return;
    setFront(card?.front ?? '');
    setBack(card?.back ?? '');
    setContext(card?.context ?? '');
    setTags(card?.tags ?? []);
    setTagDraft('');
    setFlagged(card?.flagged ?? false);
    setPreview(false);
    setError('');
  }, [open, card]);

  if (!open) return null;

  const dirty =
    !!card &&
    (front !== card.front ||
      back !== card.back ||
      context !== (card.context ?? '') ||
      flagged !== card.flagged ||
      !!tagDraft.trim() ||
      JSON.stringify(tags) !== JSON.stringify(card.tags));

  const commitDraft = () => {
    const added = normalizeTagsCsv(tagDraft);
    if (added.length > 0) {
      setTags((prev) => normalizeTags([...prev, ...added]));
    }
    setTagDraft('');
  };

  const suggestions = tagDraft.trim()
    ? allTags
        .filter((t) => !tags.includes(t) && t.includes(tagDraft.trim().toLowerCase()))
        .slice(0, 6)
    : allTags.filter((t) => !tags.includes(t)).slice(0, 6);

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    const finalTags = normalizeTags([...tags, ...normalizeTagsCsv(tagDraft)]);
    if (!front.trim() || !back.trim()) {
      setError('Both front and back are required.');
      return;
    }
    setSaving(true);
    setError('');
    try {
      await onSave({
        front: front.trim(),
        back: back.trim(),
        context:
          card && context === (card.context ?? '')
            ? undefined
            : normalizeContext(context),
        tags: finalTags,
        flagged,
      });
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save card');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-end sm:items-center justify-center bg-black/50 backdrop-blur-[1px] p-0 sm:p-4"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className="w-full sm:max-w-xl bg-white dark:bg-neutral-900 rounded-t-2xl sm:rounded-xl border border-neutral-200 dark:border-neutral-800 shadow-2xl max-h-[92svh] flex flex-col overflow-hidden">
        <div className="flex items-center justify-between px-5 py-3.5 border-b border-neutral-200 dark:border-neutral-800">
          <h2 className="text-base font-semibold text-neutral-900 dark:text-neutral-100">
            {card ? 'Edit card' : 'New card'}
          </h2>
          <div className="flex items-center gap-2">
            {card && (
              <AskCardButton
                disabled={saving || dirty}
                onClick={() => {
                  onClose();
                  onAskCard(card);
                }}
              />
            )}
            <button
              type="button"
              onClick={() => setPreview((p) => !p)}
              className="inline-flex items-center gap-1 text-xs font-medium px-2.5 py-1.5 rounded-md bg-neutral-100 dark:bg-neutral-800 text-neutral-700 dark:text-neutral-300"
            >
              {preview ? <PenLine className="size-3.5" /> : <Eye className="size-3.5" />}
              {preview ? 'Edit' : 'Preview'}
            </button>
            <button
              type="button"
              onClick={onClose}
              aria-label="Close"
              className="p-1.5 rounded-md text-neutral-500 hover:bg-neutral-100 dark:hover:bg-neutral-800"
            >
              <X className="size-4" />
            </button>
          </div>
        </div>

        <form onSubmit={handleSubmit} className="overflow-y-auto p-5 flex flex-col gap-4">
          {error && (
            <div className="text-sm text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/40 border border-red-200 dark:border-red-900 rounded-md px-3 py-2">
              {error}
            </div>
          )}

          {preview ? (
            <div className="flex flex-col gap-4">
              <div className="rounded-lg border border-neutral-200 dark:border-neutral-800 p-4">
                <div className="text-[11px] font-semibold uppercase tracking-wider text-neutral-400 mb-2">
                  Front
                </div>
                <CardContent content={front || '*Empty*'} cardStyle={cardStyle} className="card-text" />
              </div>
              <div className="rounded-lg border border-neutral-200 dark:border-neutral-800 p-4">
                <div className="text-[11px] font-semibold uppercase tracking-wider text-neutral-400 mb-2">
                  Back
                </div>
                <CardContent content={back || '*Empty*'} cardStyle={cardStyle} className="card-text" />
              </div>
            </div>
          ) : (
            <>
              <div>
                <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
                  Front (Prompt)
                </label>
                <textarea
                  value={front}
                  onChange={(e) => setFront(e.target.value)}
                  rows={3}
                  placeholder="e.g. ¿Me regala un vaso de agua?"
                  className="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
                  autoFocus={!card}
                />
              </div>

              <div>
                <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
                  Back (Answer)
                </label>
                <textarea
                  value={back}
                  onChange={(e) => setBack(e.target.value)}
                  rows={4}
                  placeholder="e.g. Could you please give me a glass of water? (Markdown supported)"
                  className="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
                />
              </div>

              <div>
                <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
                  Tags
                </label>
                <div className="flex flex-wrap items-center gap-1.5 rounded-lg border border-neutral-300 dark:border-neutral-700 bg-neutral-50 dark:bg-neutral-950 px-2.5 py-2 focus-within:ring-2 focus-within:ring-green-500/50">
                  {tags.map((t) => (
                    <span
                      key={t}
                      className="inline-flex items-center gap-1 rounded bg-neutral-200 dark:bg-neutral-800 px-2 py-0.5 text-xs font-medium text-neutral-800 dark:text-neutral-200"
                    >
                      #{t}
                      <button
                        type="button"
                        onClick={() => setTags((prev) => prev.filter((x) => x !== t))}
                        className="text-neutral-500 hover:text-neutral-900 dark:hover:text-white"
                      >
                        &times;
                      </button>
                    </span>
                  ))}
                  <input
                    type="text"
                    value={tagDraft}
                    onChange={(e) => setTagDraft(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' || e.key === ',') {
                        e.preventDefault();
                        commitDraft();
                      } else if (e.key === 'Backspace' && !tagDraft && tags.length) {
                        setTags((prev) => prev.slice(0, -1));
                      }
                    }}
                    onBlur={commitDraft}
                    placeholder="spanish, food…"
                    className="flex-1 min-w-[10ch] bg-transparent text-sm focus:outline-none"
                  />
                </div>
                {suggestions.length > 0 && (
                  <div className="mt-2 flex flex-wrap gap-1.5">
                    {suggestions.map((s) => (
                      <button
                        key={s}
                        type="button"
                        onClick={() => {
                          setTags((prev) => normalizeTags([...prev, s]));
                          setTagDraft('');
                        }}
                        className="text-xs px-2 py-0.5 rounded-full border border-neutral-200 dark:border-neutral-700 text-neutral-600 dark:text-neutral-300 hover:bg-neutral-100 dark:hover:bg-neutral-800"
                      >
                        + #{s}
                      </button>
                    ))}
                  </div>
                )}
              </div>

              <details className="group">
                <summary className="flex cursor-pointer list-none items-center gap-1.5 py-1 text-sm font-medium text-neutral-700 dark:text-neutral-300 [&::-webkit-details-marker]:hidden">
                  <ChevronRight className="size-4 transition-transform group-open:rotate-90" />
                  Context / Notes for AI
                  <span className="ml-auto text-xs font-normal text-neutral-500 dark:text-neutral-400">
                    {context.trim() ? 'Notes added' : 'Optional'}
                  </span>
                </summary>
                <textarea
                  aria-label="Context / Notes for AI"
                  value={context}
                  onChange={(event) => setContext(event.target.value)}
                  rows={3}
                  placeholder="Region, grammar, when you’d say this, or why you made this card…"
                  className="mt-2 w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50 dark:border-neutral-700 dark:bg-neutral-950"
                />
              </details>

              <label className="inline-flex items-center gap-2 text-sm text-neutral-700 dark:text-neutral-300 cursor-pointer">
                <input
                  type="checkbox"
                  checked={flagged}
                  onChange={(e) => setFlagged(e.target.checked)}
                  className="size-4 rounded border-neutral-400 accent-orange-500"
                />
                Flag for review / LLM follow-up
              </label>
            </>
          )}

          <div className="flex items-center justify-between pt-2 border-t border-neutral-200 dark:border-neutral-800 safe-bottom">
            {card && onDelete ? (
              <button
                type="button"
                onClick={async () => {
                  if (confirm('Delete this card?')) {
                    await onDelete();
                    onClose();
                  }
                }}
                className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg text-sm font-medium text-red-600 dark:text-red-400 hover:bg-red-50 dark:hover:bg-red-950/40"
              >
                <Trash2 className="size-4" />
                Delete
              </button>
            ) : (
              <div />
            )}
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={onClose}
                className="px-4 py-2 rounded-lg text-sm font-medium text-neutral-600 dark:text-neutral-300 hover:bg-neutral-100 dark:hover:bg-neutral-800"
              >
                Cancel
              </button>
              <button
                type="submit"
                disabled={saving}
                className="px-5 py-2 rounded-lg text-sm font-semibold bg-green-600 hover:bg-green-700 text-white disabled:opacity-50"
              >
                {saving ? 'Saving…' : 'Save card'}
              </button>
            </div>
          </div>
        </form>
      </div>
    </div>
  );
}
