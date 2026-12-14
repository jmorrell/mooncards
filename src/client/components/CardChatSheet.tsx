import { useEffect, useRef, useState, type KeyboardEvent as ReactKeyboardEvent } from 'react';
import {
  ArrowUp, BookOpen, Check, CloudOff, ExternalLink, Globe, LoaderCircle,
  MessagesSquare, Pencil, Plus, Sparkles, Trash2, X,
} from 'lucide-react';
import type {
  CardRecord,
  ChatAction,
  ChatMessage,
  ChatRequest,
  ChatResponse,
} from '../../shared/core.js';
import { ApiError } from '../lib/api.js';
import { CardContent } from './CardContent.js';

const suggestions = [
  { icon: BookOpen, text: 'Explain nuance & usage' },
  { icon: MessagesSquare, text: 'Give 2 example sentences' },
  { icon: Globe, text: 'Check regional usage online' },
  { icon: Pencil, text: 'Improve this card' },
];

type ActionKind = 'create_card' | 'update_card' | 'delete_card';

const badges: Record<
  ActionKind,
  { label: string; icon: typeof Plus; tone: string }
> = {
  create_card: {
    label: 'Created',
    icon: Plus,
    tone: 'bg-green-100 text-green-800 dark:bg-green-950 dark:text-green-300',
  },
  update_card: {
    label: 'Updated',
    icon: Check,
    tone: 'bg-amber-100 text-amber-900 dark:bg-amber-950 dark:text-amber-300',
  },
  delete_card: {
    label: 'Deleted',
    icon: Trash2,
    tone: 'bg-red-100 text-red-800 dark:bg-red-950 dark:text-red-300',
  },
};

type Turn = ChatMessage & Partial<Pick<ChatResponse, 'actions' | 'sources'>>;

interface CardChatSheetProps {
  card: CardRecord;
  online: boolean;
  onClose: () => void;
  onChat: (request: ChatRequest) => Promise<ChatResponse>;
  onCardsMutated: (actions: ChatAction[]) => Promise<void>;
}

export function AskCardButton({ onClick, disabled = false }: {
  onClick: () => void;
  disabled?: boolean;
}) {
  const label = disabled ? 'Save edits before asking AI' : 'Ask AI about this card';
  return (
    <button
      type="button"
      disabled={disabled}
      title={label}
      aria-label={label}
      aria-haspopup="dialog"
      onClick={(event) => {
        event.stopPropagation();
        onClick();
      }}
      className="inline-flex size-8 shrink-0 items-center justify-center rounded-lg text-green-700 hover:bg-green-50 dark:text-green-400 dark:hover:bg-green-950 disabled:opacity-40"
    >
      <Sparkles className="size-4" />
    </button>
  );
}

function actionArguments(action: ChatAction): Record<string, unknown> {
  if (action.arguments && typeof action.arguments === 'object') {
    return action.arguments;
  }
  if (typeof action.arguments_json === 'string') {
    try {
      const parsed: unknown = JSON.parse(action.arguments_json);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        return parsed as Record<string, unknown>;
      }
    } catch {
      // Ignore malformed tool arguments.
    }
  }
  return {};
}

function actionKind(action: ChatAction): ActionKind | null {
  const candidates: unknown[] = [action.type, action.name, actionArguments(action).name];
  for (const value of candidates) {
    if (value === 'create_card' || value === 'update_card' || value === 'delete_card') {
      return value;
    }
  }
  return null;
}

function actionCardFront(action: ChatAction): string | null {
  const cardValue = action.card;
  if (
    cardValue &&
    typeof cardValue === 'object' &&
    'front' in cardValue &&
    typeof cardValue.front === 'string'
  ) {
    return cardValue.front;
  }
  const args = actionArguments(action);
  if (typeof args.front === 'string') return args.front;
  return null;
}

function isDeleteOf(action: ChatAction, uuid: string): boolean {
  if (actionKind(action) !== 'delete_card') return false;
  const args = actionArguments(action);
  return [action.uuid, action.card_uuid, args.uuid, args.card_uuid].some(
    (value) => value === uuid,
  );
}

function Reply({ turn, card }: { turn: Turn; card: CardRecord }) {
  return (
    <div className="flex min-w-0 shrink-0 flex-col items-start gap-2.5">
      <CardContent
        content={turn.content}
        className="max-w-full overflow-x-auto text-[15px] leading-relaxed [overflow-wrap:anywhere] [&_a]:text-green-700 dark:[&_a]:text-green-400 [&_a]:underline"
      />
      {!!turn.sources?.length && (
        <div className="flex w-full flex-wrap gap-1.5" aria-label="Web sources">
          {turn.sources.map(({ title, url }) => (
            <a
              key={url}
              href={url}
              target="_blank"
              rel="noopener noreferrer"
              title={url}
              className="inline-flex max-w-full items-center gap-1.5 rounded-full border border-neutral-200 px-2.5 py-1.5 text-xs text-neutral-600 hover:bg-neutral-50 dark:border-neutral-700 dark:text-neutral-300 dark:hover:bg-neutral-800"
            >
              <Globe className="size-3.5 shrink-0" />
              <span className="truncate">{title}</span>
              <ExternalLink className="size-3 shrink-0" />
            </a>
          ))}
        </div>
      )}
      {turn.actions?.map((action, i) => {
        const kind = actionKind(action);
        if (!kind) return null;
        const { label, tone, icon: Icon } = badges[kind];
        const uuid =
          typeof action.uuid === 'string'
            ? action.uuid
            : typeof action.card_uuid === 'string'
              ? action.card_uuid
              : typeof actionArguments(action).uuid === 'string'
                ? (actionArguments(action).uuid as string)
                : undefined;
        const name =
          actionCardFront(action) ??
          (kind === 'delete_card' && uuid === card.uuid ? card.front : 'card');
        return (
          <span
            key={i}
            className={`inline-flex max-w-full items-center gap-1.5 rounded-md px-2 py-1.5 text-xs font-medium ${tone}`}
          >
            <Icon className="size-3.5 shrink-0" />
            {label} <span className="truncate">{name}</span>
          </span>
        );
      })}
    </div>
  );
}

export function CardChatSheet({ card, online, onClose, onChat, onCardsMutated }: CardChatSheetProps) {
  const dialog = useRef<HTMLDialogElement>(null);
  const transcript = useRef<HTMLDivElement>(null);
  const [turns, setTurns] = useState<Turn[]>([]);
  const [draft, setDraft] = useState('');
  const [pending, setPending] = useState(false);
  const [error, setError] = useState('');
  const [deleted, setDeleted] = useState(false);

  useEffect(() => {
    const el = dialog.current!;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    el.showModal();
    // On iOS the keyboard shrinks the visual viewport but not the layout viewport.
    const viewport = window.visualViewport;
    const resize = () => {
      if (!viewport) return;
      el.style.setProperty('--chat-height', viewport.height + 'px');
      el.style.setProperty('--chat-top', viewport.offsetTop + 'px');
    };
    resize();
    viewport?.addEventListener('resize', resize);
    viewport?.addEventListener('scroll', resize);
    return () => {
      viewport?.removeEventListener('resize', resize);
      viewport?.removeEventListener('scroll', resize);
      document.body.style.overflow = previousOverflow;
      el.close();
    };
  }, []);

  useEffect(() => {
    const el = transcript.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [turns, pending, error]);

  const clear = () => {
    setTurns([]);
    setDraft('');
    setError('');
  };

  const ask = async (value: string) => {
    const content = value.trim();
    if (!online || pending || deleted || !content) return;
    const next: Turn[] = [...turns, { role: 'user', content }];
    setTurns(next);
    setDraft('');
    setError('');
    setPending(true);
    const { uuid, front, back, tags, context } = card;
    try {
      const result = await onChat({
        card_uuid: uuid,
        card_snapshot: { front, back, tags, context },
        messages: next.slice(-23).map(({ role, content: messageContent }) => ({
          role,
          content: messageContent,
        })),
      });
      const raw = result as ChatResponse & { reply?: string; mutated?: boolean };
      const replyText = result.text || raw.reply || '';
      const actions = result.actions ?? [];
      const sources = result.sources;
      const protectedReply =
        replyText || (actions.length > 0 ? 'The changes below were saved.' : '');
      setTurns([...next, { role: 'assistant', content: protectedReply, sources, actions }]);
      if ((actions.length > 0 || raw.mutated) && !deleted) {
        if (actions.some((action) => isDeleteOf(action, uuid))) setDeleted(true);
        // Always refresh the deck, even if the sheet closed during the request.
        await onCardsMutated(actions).catch(() =>
          setError('Changes saved. Sync again to refresh your deck.'),
        );
      }
    } catch (err) {
      setTurns(turns);
      setDraft((current) => current || content);
      setError(
        err instanceof ApiError
          ? err.message
          : 'Couldn’t reach AI. Check your connection and try again.',
      );
    } finally {
      setPending(false);
    }
  };

  const handleKeyDown = (event: ReactKeyboardEvent<HTMLTextAreaElement>) => {
    if (
      event.key === 'Enter' &&
      !event.shiftKey &&
      !event.nativeEvent.isComposing &&
      window.matchMedia('(pointer: fine)').matches
    ) {
      event.preventDefault();
      ask(draft);
    }
  };

  return (
    <dialog
      ref={dialog}
      aria-labelledby="card-chat-title"
      onKeyDown={(event) => event.stopPropagation()}
      onCancel={(e) => {
        e.preventDefault();
        onClose();
      }}
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
      className="fixed inset-x-0 top-[var(--chat-top,0px)] bottom-auto m-0 h-[var(--chat-height,100dvh)] max-h-none w-full max-w-none bg-transparent p-0 text-neutral-900 backdrop:bg-black/45 backdrop:backdrop-blur-[2px] open:flex open:items-end open:justify-center sm:open:items-center dark:text-neutral-100"
    >
      <section className="flex h-[88%] max-h-[44rem] w-full max-w-xl flex-col overflow-hidden rounded-t-3xl bg-white shadow-2xl sm:rounded-2xl dark:bg-neutral-900">
        <header className="flex shrink-0 items-center gap-3 border-b border-neutral-200 px-4 py-3 dark:border-neutral-800">
          <div className="grid size-10 shrink-0 place-items-center rounded-2xl bg-green-50 text-green-700 dark:bg-green-950 dark:text-green-400">
            <Sparkles className="size-5" />
          </div>
          <div className="min-w-0 flex-1">
            <h2 id="card-chat-title" className="font-semibold">
              Ask AI
            </h2>
            <p className="truncate text-sm text-neutral-500 dark:text-neutral-400">
              {card.front}
            </p>
          </div>
          <button
            type="button"
            disabled={pending || !(turns.length || draft || error)}
            onClick={clear}
            className="py-2 text-sm font-medium text-neutral-600 disabled:opacity-40 dark:text-neutral-300"
          >
            Clear
          </button>
          <button
            type="button"
            aria-label="Close chat"
            onClick={onClose}
            className="rounded-full p-2 hover:bg-neutral-100 dark:hover:bg-neutral-800"
          >
            <X className="size-5" />
          </button>
        </header>

        <div
          ref={transcript}
          role="log"
          aria-live="polite"
          className="flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto overscroll-contain px-5 py-5"
        >
          {!turns.length && !deleted && (
            <div className="my-auto">
              <h3 className="mb-2 text-xl font-semibold tracking-tight">
                What would you like to know?
              </h3>
              <p className="mb-5 text-sm leading-relaxed text-neutral-500 dark:text-neutral-400">
                Ask about either side of the card, look up a source, or request a change.
              </p>
              <div className="flex flex-wrap gap-2">
                {suggestions.map(({ icon: Icon, text }) => (
                  <button
                    key={text}
                    type="button"
                    disabled={!online}
                    onClick={() => ask(text)}
                    className="inline-flex items-center gap-2 rounded-full border border-neutral-200 px-3.5 py-2.5 text-left text-sm font-medium hover:bg-green-50 disabled:opacity-50 dark:border-neutral-700 dark:hover:bg-green-950"
                  >
                    <Icon className="size-4 shrink-0 text-green-700 dark:text-green-400" />
                    {text}
                  </button>
                ))}
              </div>
            </div>
          )}
          {turns.map((turn, index) =>
            turn.role === 'user' ? (
              <div
                key={index}
                className="max-w-[88%] self-end whitespace-pre-wrap rounded-2xl rounded-br-sm bg-neutral-100 px-4 py-2.5 text-[15px] [overflow-wrap:anywhere] dark:bg-neutral-800"
              >
                {turn.content}
              </div>
            ) : (
              <Reply key={index} turn={turn} card={card} />
            ),
          )}
          {pending && (
            <div className="inline-flex items-center gap-2 text-sm text-neutral-500 dark:text-neutral-400">
              <LoaderCircle className="size-4 animate-spin" />
              {turns.at(-1)?.role === 'assistant' ? 'Syncing cards…' : 'Thinking…'}
            </div>
          )}
          {error && online && (
            <p role="alert" className="text-sm text-red-600 dark:text-red-400">
              {error}
            </p>
          )}
        </div>

        <footer className="safe-bottom shrink-0 px-4">
          {deleted ? (
            <p role="status" className="mb-4 text-center text-sm text-neutral-500">
              This card was deleted.
            </p>
          ) : !online ? (
            <p
              role="status"
              className="mb-4 flex items-center gap-2 rounded-xl bg-amber-50 p-3 text-sm text-amber-900 dark:bg-amber-950 dark:text-amber-200"
            >
              <CloudOff className="size-4 shrink-0" /> Connect to the internet to ask AI about this
              card
            </p>
          ) : (
            <form
              onSubmit={(event) => {
                event.preventDefault();
                ask(draft);
              }}
              className="flex items-end gap-2 rounded-2xl border border-neutral-300 bg-neutral-50 p-1.5 focus-within:ring-2 focus-within:ring-green-500/40 dark:border-neutral-700 dark:bg-neutral-950"
            >
              <textarea
                aria-label="Ask about this card"
                placeholder="Ask about this card…"
                value={draft}
                maxLength={4000}
                rows={1}
                onChange={(event) => setDraft(event.target.value)}
                onKeyDown={handleKeyDown}
                className="max-h-28 min-h-10 min-w-0 flex-1 resize-none bg-transparent px-2 py-2 text-base leading-6 outline-none [field-sizing:content]"
              />
              <button
                type="submit"
                aria-label="Send message"
                disabled={pending || !draft.trim()}
                className="grid size-10 shrink-0 place-items-center rounded-xl bg-green-700 text-white hover:bg-green-800 disabled:opacity-40 dark:bg-green-600"
              >
                <ArrowUp className="size-5" />
              </button>
            </form>
          )}
          <p className="py-2.5 text-center text-xs text-neutral-500 dark:text-neutral-400">
            Closing clears the chat. Card changes are saved.
          </p>
        </footer>
      </section>
    </dialog>
  );
}
