import {
  normalizeContext,
  workerBuildChatPrompt,
  workerFormatWebSearch,
  workerParseAiResponse,
  workerParseCardCreate,
  workerParseCardPatch,
  type CardRecord,
  type ChatMessage,
  type ChatRequest,
  type ChatSource,
  type ParsedAiCompletion,
  type ParsedToolCall,
} from '../shared/worker-core.js';
import { createCard, deleteCard, getCardByUuid, listCards, updateCard } from './db.js';
import type { DoEnv } from './env.js';

const PRIMARY_MODEL = '@cf/qwen/qwen3.8-27b';
const FALLBACK_MODEL = '@cf/meta/llama-3.3-70b-instruct-fp8-fast';
const MAX_TURNS = 6;
const MAX_TOKENS = 1536;

interface WorkersAiBinding {
  run(model: string, input: Record<string, unknown>): Promise<unknown>;
  websearch(options: { gatewayId: string; query: string; limit: number }): Promise<unknown>;
}

export type CardChatAction =
  | {
      type: 'create_card';
      uuid: string;
      card_uuid: string;
      summary: string;
      card: CardRecord;
    }
  | {
      type: 'update_card';
      uuid: string;
      card_uuid: string;
      summary: string;
      card: CardRecord;
    }
  | {
      type: 'delete_card';
      uuid: string;
      card_uuid: string;
      summary: string;
    };

export interface CardChatResponse {
  reply: string;
  sources: ChatSource[];
  actions: CardChatAction[];
  mutated: boolean;
}

function cardDetails(card: CardRecord) {
  return {
    uuid: card.uuid,
    front: card.front,
    back: card.back,
    tags: card.tags,
    context: card.context,
    flagged: card.flagged,
  };
}

const toolDefinitions = [
  {
    type: 'function' as const,
    function: {
      name: 'web_search',
      description: 'Find reliable evidence for factual or language usage questions.',
      parameters: {
        type: 'object',
        properties: {
          query: { type: 'string', description: 'Public search terms only' },
          limit: { type: 'integer', description: 'Number of results, up to six' },
        },
        required: ['query'],
        additionalProperties: false,
      },
    },
  },
  {
    type: 'function' as const,
    function: {
      name: 'search_cards',
      description: 'Find up to ten related cards in the learner’s deck.',
      parameters: {
        type: 'object',
        properties: {
          search: { type: 'string', description: 'Keywords or #tag' },
          tags: {
            type: 'array',
            items: { type: 'string' },
            description: 'Card tags',
          },
        },
        additionalProperties: false,
      },
    },
  },
  {
    type: 'function' as const,
    function: {
      name: 'create_card',
      description: 'Add a requested flashcard with useful creation context.',
      parameters: {
        type: 'object',
        properties: {
          front: { type: 'string', description: 'Prompt in Markdown' },
          back: { type: 'string', description: 'Concise answer in Markdown' },
          tags: {
            type: 'array',
            items: { type: 'string' },
            description: 'Card tags',
          },
          context: {
            type: 'string',
            description:
              'Include the usage scenario, region, grammar or reason for creating this card.',
          },
        },
        required: ['front', 'back'],
        additionalProperties: false,
      },
    },
  },
  {
    type: 'function' as const,
    function: {
      name: 'update_card',
      description:
        'Edit only requested fields. Preserve other fields and review history.',
      parameters: {
        type: 'object',
        properties: {
          uuid: { type: 'string', description: 'Exact UUID of an existing card' },
          front: { type: 'string', description: 'Prompt in Markdown' },
          back: { type: 'string', description: 'Concise answer in Markdown' },
          tags: {
            type: 'array',
            items: { type: 'string' },
            description: 'Card tags',
          },
          context: { type: 'string', description: 'Creation context or usage notes' },
          flagged: { type: 'boolean', description: 'Flag for review' },
        },
        required: ['uuid'],
        additionalProperties: false,
      },
    },
  },
  {
    type: 'function' as const,
    function: {
      name: 'delete_card',
      description: 'Remove a card only at the learner’s explicit request.',
      parameters: {
        type: 'object',
        properties: {
          uuid: { type: 'string', description: 'Exact UUID of an existing card' },
        },
        required: ['uuid'],
        additionalProperties: false,
      },
    },
  },
];

type TranscriptMessage =
  | { role: 'user' | 'assistant'; content: string; tool_calls?: unknown[] }
  | { role: 'tool'; content: string; tool_call_id: string; name: string };

function parseToolArguments(call: ParsedToolCall): Record<string, unknown> {
  const parsed: unknown = JSON.parse(call.arguments_json);
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    throw new Error('Tool call arguments must be a JSON object.');
  }
  return parsed as Record<string, unknown>;
}

export async function runCardChat(
  env: DoEnv,
  userId: number,
  request: ChatRequest,
): Promise<CardChatResponse> {
  const stored = request.card_uuid
    ? await getCardByUuid(env.SQL, userId, request.card_uuid)
    : null;
  const card = stored
    ? cardDetails(stored.card)
    : request.card_snapshot
      ? { ...request.card_snapshot, uuid: request.card_uuid ?? undefined }
      : null;
  const currentFront = card?.front;
  const systemPrompt = workerBuildChatPrompt(JSON.stringify(card ?? null));

  const actions: CardChatAction[] = [];
  const sources = new Map<string, ChatSource>();
  const ai = env.AI as unknown as WorkersAiBinding;

  async function webSearch(query: string, rawLimit: unknown): Promise<string> {
    const requested =
      typeof rawLimit === 'number' && Number.isFinite(rawLimit) ? Math.floor(rawLimit) : 4;
    const limit = Math.max(1, Math.min(6, requested));
    try {
      const response = await ai.websearch({ gatewayId: 'default', query, limit });
      if (response instanceof Response && !response.ok) {
        throw new Error('Search unavailable');
      }
      const body = response instanceof Response ? await response.json() : response;
      const rawJson = typeof body === 'string' ? body : JSON.stringify(body);
      const formatted = workerFormatWebSearch(rawJson, limit);
      for (const source of formatted.sources) {
        sources.set(source.url, source);
      }
      return formatted.text;
    } catch {
      return 'Web search is unavailable. Tell the learner you could not verify this online.';
    }
  }

  async function runTool(call: ParsedToolCall): Promise<string> {
    try {
      const args = parseToolArguments(call);
      switch (call.name) {
        case 'web_search': {
          const query = typeof args.query === 'string' ? args.query.trim() : '';
          if (!query) return 'Query is required.';
          return await webSearch(query, args.limit);
        }
        case 'search_cards': {
          const search = typeof args.search === 'string' ? args.search : undefined;
          const tags = Array.isArray(args.tags)
            ? args.tags.filter((tag): tag is string => typeof tag === 'string')
            : undefined;
          const { cards } = await listCards(env.SQL, userId, { search, tags, perPage: 10 });
          return JSON.stringify(cards.map(cardDetails));
        }
        case 'create_card': {
          const parsed = workerParseCardCreate(args);
          const existing = actions.find(
            (action): action is Extract<CardChatAction, { type: 'create_card' }> =>
              action.type === 'create_card' &&
              action.card.front === parsed.front &&
              action.card.back === parsed.back,
          );
          if (existing) {
            return `Already created card ${existing.uuid}. Do not create it again.`;
          }
          const cleanedContext = normalizeContext(
            parsed.context_mode === 'set' ? parsed.context : null,
          );
          const context =
            cleanedContext ??
            (currentFront
              ? `Follow-up while studying “${currentFront.slice(0, 200)}”.`
              : `Practice for ${parsed.front.slice(0, 200)}.`);
          const created = await createCard(env.SQL, userId, {
            front: parsed.front,
            back: parsed.back,
            tags: parsed.tags,
            context,
            flagged: parsed.flagged,
          });
          actions.push({
            type: 'create_card',
            uuid: created.uuid,
            card_uuid: created.uuid,
            summary: `Created “${created.front.slice(0, 60)}”`,
            card: created,
          });
          return JSON.stringify(cardDetails(created));
        }
        case 'update_card': {
          const uuid = typeof args.uuid === 'string' ? args.uuid.trim() : '';
          if (!uuid) throw new Error('uuid is required.');
          const hasPatchField = ['front', 'back', 'tags', 'context', 'flagged'].some(
            (key) => args[key] !== undefined,
          );
          if (!hasPatchField) {
            throw new Error('At least one field to update is required.');
          }
          const parsed = workerParseCardPatch(args);
          const updated = await updateCard(env.SQL, userId, uuid, {
            front: parsed.front,
            back: parsed.back,
            context_mode: parsed.context_mode,
            context: parsed.context,
            tags: parsed.tags,
            flagged: parsed.flagged,
          });
          if (!updated) return 'Card not found. It may need to sync first.';
          actions.push({
            type: 'update_card',
            uuid,
            card_uuid: uuid,
            summary: `Updated “${updated.front.slice(0, 60)}”`,
            card: updated,
          });
          return JSON.stringify(cardDetails(updated));
        }
        case 'delete_card': {
          const uuid = typeof args.uuid === 'string' ? args.uuid.trim() : '';
          if (!uuid) throw new Error('uuid is required.');
          const deleted = await deleteCard(env.SQL, userId, uuid);
          if (!deleted) return 'Card not found. Nothing was deleted.';
          actions.push({
            type: 'delete_card',
            uuid,
            card_uuid: uuid,
            summary: 'Deleted card',
          });
          return 'Card deleted.';
        }
        default:
          return `Unknown tool: ${call.name}`;
      }
    } catch (err) {
      return err instanceof Error ? err.message : 'Tool call failed.';
    }
  }

  const transcript: TranscriptMessage[] = request.messages.map(
    (message: ChatMessage): TranscriptMessage => ({
      role: message.role,
      content: message.content,
    }),
  );

  let reply = '';
  let useFallback = false;

  for (let turn = 1; turn <= MAX_TURNS; turn += 1) {
    const finalTurn = turn >= MAX_TURNS;
    const system = systemPrompt + (finalTurn ? '\nAnswer now using the results so far. No more tools.' : '');
    const input: Record<string, unknown> = {
      messages: [{ role: 'system', content: system }, ...transcript],
      max_tokens: MAX_TOKENS,
      temperature: 0.3,
    };
    if (!finalTurn) {
      input.tools = toolDefinitions;
    }

    const prefix = `call_${turn}_`;
    let completion: ParsedAiCompletion | undefined;
    if (!useFallback) {
      try {
        const raw = await ai.run(PRIMARY_MODEL, {
          ...input,
          chat_template_kwargs: { enable_thinking: false },
        });
        completion = workerParseAiResponse(
          typeof raw === 'string' ? raw : JSON.stringify(raw),
          prefix,
        );
      } catch {
        useFallback = true;
      }
    }
    if (!completion) {
      try {
        const raw = await ai.run(FALLBACK_MODEL, input);
        completion = workerParseAiResponse(
          typeof raw === 'string' ? raw : JSON.stringify(raw),
          prefix,
        );
        useFallback = true;
      } catch {
        break;
      }
    }

    if (finalTurn && completion.calls.length > 0) {
      reply = 'I reached the tool limit. Please narrow your question.';
      break;
    }
    if (completion.calls.length === 0) {
      reply = completion.text;
      break;
    }

    transcript.push({
      role: 'assistant',
      content: completion.text,
      tool_calls: completion.calls.map((call) => ({
        id: call.id,
        type: 'function',
        function: { name: call.name, arguments: call.arguments_json },
      })),
    });
    for (const call of completion.calls) {
      const result = await runTool(call);
      transcript.push({
        role: 'tool',
        tool_call_id: call.id,
        name: call.name,
        content: result,
      });
    }
  }

  if (!reply && actions.length === 0) {
    throw new Error('No assistant response');
  }
  return {
    reply: reply || 'The changes below were saved, but I couldn’t finish my reply.',
    sources: [...sources.values()],
    actions,
    mutated: actions.length > 0,
  };
}
