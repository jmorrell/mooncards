import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { WebStandardStreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js';
import { z } from 'zod';
import {
  applyReviewToDb,
  bulkCreateCards,
  createCard,
  deleteCard,
  getAllActiveCards,
  getCardByUuid,
  getCardReviews,
  getStudyStats,
  listCards,
  renameTag,
  selectDueCards,
  updateCard,
} from './db.js';
import { computeTagSummaries, normalizeTags } from '../shared/worker-core.js';
import type { AuthUser, DoEnv } from './env.js';
import type { SqlStore } from './sql.js';

function jsonText(data: unknown) {
  return {
    content: [{ type: 'text' as const, text: JSON.stringify(data, null, 2) }],
  };
}

function errorText(message: string) {
  return {
    isError: true,
    content: [{ type: 'text' as const, text: message }],
  };
}

const cardContext = z.string().nullable().optional().describe(
  'Include helpful creation context for each card whenever possible. Note dialect or region, grammar, a usage scenario, or why the learner wanted this card. Omit on update to preserve notes, or pass null to clear them.',
);

export function createMcpServer(db: SqlStore, user: AuthUser): McpServer {
  const server = new McpServer({
    name: 'moon-cards',
    version: '1.0.0',
  });

  server.tool(
    'list_cards',
    'List and search flashcards. Supports free-text search, #tag tokens, is:flagged, is:due, is:new, OR tag lists, and pagination.',
    {
      search: z
        .string()
        .optional()
        .describe('Search query (supports keywords, #tag, is:flagged, is:due, is:new)'),
      tags: z
        .array(z.string())
        .optional()
        .describe('Filter to cards matching ANY of these tags'),
      flagged: z.boolean().optional().describe('Filter by flagged state'),
      status: z
        .enum(['all', 'due', 'new', 'scheduled'])
        .optional()
        .describe('Filter by FSRS scheduling bucket'),
      page: z.number().int().min(1).optional().describe('Page number (default 1)'),
      per_page: z.number().int().min(1).max(200).optional().describe('Items per page (default 50)'),
    },
    async (args) => {
      const result = await listCards(db, user.id, {
        search: args.search,
        tags: args.tags,
        flagged: args.flagged,
        status: args.status,
        page: args.page,
        perPage: args.per_page,
      });
      return jsonText(result);
    },
  );

  server.tool(
    'get_card',
    'Fetch a single flashcard by UUID, including its FSRS scheduling state and recent review history.',
    {
      uuid: z.string().min(1).describe('The card UUID'),
    },
    async ({ uuid }) => {
      const found = await getCardByUuid(db, user.id, uuid);
      if (!found) return errorText(`Card not found: ${uuid}`);
      const recent_reviews = await getCardReviews(db, user.id, found.id, 15);
      return jsonText({ card: found.card, recent_reviews });
    },
  );

  server.tool(
    'create_card',
    'Create a single flashcard. Front and back support Markdown (bold, italics, bullet lists, tables, etc.). Keep answers concise when possible so multiple-choice mode works cleanly.',
    {
      context: cardContext,
      front: z.string().min(1).describe('Prompt / front side of the card (Markdown supported)'),
      back: z.string().min(1).describe('Answer / back side of the card (Markdown supported)'),
      tags: z
        .array(z.string())
        .optional()
        .describe('Tags/deck labels for organizing cards, e.g. ["spanish", "food", "mexico"]'),
      flagged: z.boolean().optional().describe('Whether to mark the card as flagged'),
    },
    async (input) => {
      const card = await createCard(db, user.id, input);
      return jsonText({ card });
    },
  );

  server.tool(
    'bulk_create_cards',
    'Create up to 100 flashcards in one call. Ideal for generating a themed vocabulary deck (e.g., ordering street food in Mexico, airport phrases, colloquial slang). Automatically skips exact front-text duplicates by default.',
    {
      cards: z
        .array(
          z.object({
            front: z.string().min(1).describe('Front/prompt text'),
            back: z.string().min(1).describe('Back/answer text'),
            context: cardContext,
            tags: z.array(z.string()).optional().describe('Per-card tags'),
            flagged: z.boolean().optional(),
          }),
        )
        .min(1)
        .max(100)
        .describe('Array of cards to create'),
      shared_tags: z
        .array(z.string())
        .optional()
        .describe('Tags applied to every card in this batch (merged with per-card tags)'),
      skip_duplicates: z
        .boolean()
        .optional()
        .default(true)
        .describe('Skip cards whose front text already exists (case-insensitive). Defaults to true.'),
    },
    async ({ cards, shared_tags, skip_duplicates }) => {
      const shared = normalizeTags(shared_tags ?? []);
      const inputs = cards.map((c) => ({
        ...c,
        tags: normalizeTags([...shared, ...(c.tags || [])]),
      }));
      const result = await bulkCreateCards(db, user.id, inputs, {
        skipDuplicates: skip_duplicates ?? true,
      });
      return jsonText({
        created_count: result.created.length,
        skipped_count: result.skipped,
        cards: result.created,
      });
    },
  );

  server.tool(
    'update_card',
    'Update an existing flashcard by UUID. Only provided fields are changed; FSRS review history is preserved.',
    {
      uuid: z.string().min(1).describe('The UUID of the card to update'),
      context: cardContext,
      front: z.string().min(1).optional().describe('New front content'),
      back: z.string().min(1).optional().describe('New back content'),
      tags: z.array(z.string()).optional().describe('Replacement list of tags for this card'),
      flagged: z.boolean().optional().describe('Set or clear the flagged marker'),
    },
    async ({ uuid, ...patch }) => {
      const updated = await updateCard(db, user.id, uuid, patch);
      if (!updated) return errorText(`Card not found: ${uuid}`);
      return jsonText({ card: updated });
    },
  );

  server.tool(
    'delete_card',
    'Delete a flashcard by UUID.',
    {
      uuid: z.string().min(1).describe('The UUID of the card to delete'),
    },
    async ({ uuid }) => {
      const ok = await deleteCard(db, user.id, uuid);
      if (!ok) return errorText(`Card not found: ${uuid}`);
      return jsonText({ deleted: true, uuid });
    },
  );

  server.tool(
    'bulk_delete_cards',
    'Delete multiple flashcards by UUID.',
    {
      uuids: z.array(z.string().min(1)).min(1).max(100).describe('UUIDs of cards to delete'),
    },
    async ({ uuids }) => {
      let deleted = 0;
      const missing: string[] = [];
      for (const uuid of uuids) {
        const ok = await deleteCard(db, user.id, uuid);
        if (ok) deleted++;
        else missing.push(uuid);
      }
      return jsonText({ deleted_count: deleted, not_found: missing });
    },
  );

  server.tool(
    'list_tags',
    'List all tags currently attached to active cards, along with total, due, and new card counts for each tag.',
    {},
    async () => {
      const cards = await getAllActiveCards(db, user.id);
      const tags = computeTagSummaries(cards, Date.now());
      return jsonText({ total_tags: tags.length, tags });
    },
  );

  server.tool(
    'rename_tag',
    'Rename or merge a tag across all cards that carry it.',
    {
      old_name: z.string().min(1).describe('Current tag name'),
      new_name: z.string().min(1).describe('New tag name (merges if it already exists)'),
    },
    async ({ old_name, new_name }) => {
      try {
        const result = await renameTag(db, user.id, old_name, new_name);
        return jsonText(result);
      } catch (err) {
        return errorText(err instanceof Error ? err.message : 'Failed to rename tag');
      }
    },
  );

  server.tool(
    'get_study_stats',
    'Get a full overview of study progress: total/due/new/flagged counts, per-tag breakdown, 30-day review activity, hardest cards (highest lapses/difficulty), and flagged cards.',
    {},
    async () => {
      const stats = await getStudyStats(db, user.id);
      return jsonText(stats);
    },
  );

  server.tool(
    'get_due_cards',
    'Get cards currently due for review (overdue first, followed by new cards), optionally filtered by tags.',
    {
      limit: z.number().int().min(1).max(100).optional().describe('Maximum cards to return (default 20)'),
      tags: z.array(z.string()).optional().describe('Optional tags filter (OR semantics)'),
      include_new: z.boolean().optional().describe('Include never-reviewed cards (default true)'),
    },
    async ({ limit, tags, include_new }) => {
      const res = await selectDueCards(db, user.id, {
        limit: limit ?? 20,
        tags,
        includeNew: include_new ?? true,
      });
      return jsonText(res);
    },
  );

  server.tool(
    'review_card',
    'Grade a card using FSRS (Again, Hard, Good, Easy) and reschedule its next due date.',
    {
      uuid: z.string().min(1).describe('Card UUID'),
      rating: z.enum(['Again', 'Hard', 'Good', 'Easy']).describe('FSRS recall rating'),
      mode: z.enum(['flashcard', 'choice']).optional().describe('Review mode (default flashcard)'),
    },
    async ({ uuid, rating, mode }) => {
      const outcome = await applyReviewToDb(db, user.id, uuid, rating, { mode });
      if (outcome.status === 'not_found') return errorText(`Card not found: ${uuid}`);
      if (outcome.status === 'invalid_rating') return errorText(`Invalid rating: ${rating}`);
      return jsonText({ status: outcome.status, card: outcome.card });
    },
  );

  return server;
}

export async function handleMcpRequest(
  request: Request,
  env: DoEnv,
  user: AuthUser,
): Promise<Response> {
  const accept = request.headers.get('accept') || '';
  let reqToHandle = request;
  if (
    request.method === 'POST' &&
    (!accept.includes('application/json') || !accept.includes('text/event-stream'))
  ) {
    const headers = new Headers(request.headers);
    headers.set('accept', 'application/json, text/event-stream');
    reqToHandle = new Request(request, { headers });
  }

  const server = createMcpServer(env.SQL, user);
  const transport = new WebStandardStreamableHTTPServerTransport({
    sessionIdGenerator: undefined,
    enableJsonResponse: true,
  });

  await server.connect(transport);
  try {
    return await transport.handleRequest(reqToHandle);
  } finally {
    await transport.close().catch(() => {});
    await server.close().catch(() => {});
  }
}
