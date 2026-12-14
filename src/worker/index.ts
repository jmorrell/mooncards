import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { authenticateRequest } from './auth.js';
import { createApiRouter } from './api.js';
import { handleMcpRequest } from './mcp.js';
import { registerOAuthRoutes } from './oauth.js';
import type { DoEnv, Env } from './env.js';

export function createDoApp() {
  const app = new Hono<{ Bindings: DoEnv }>();

  app.get('/health', async (c) => {
    try {
      await c.env.SQL.first('SELECT 1 as ok');
      return c.json({
        ok: true,
        service: 'moon-cards',
        storage: 'durable-object-sqlite',
        time: new Date().toISOString(),
      });
    } catch (err) {
      return c.json(
        { ok: false, error: err instanceof Error ? err.message : 'db error' },
        500,
      );
    }
  });

  // OAuth 2.1 + PKCE + Dynamic Client Registration for MCP clients
  registerOAuthRoutes(app);

  // CORS for MCP clients
  const mcpCors = cors({
    origin: '*',
    allowMethods: ['GET', 'POST', 'DELETE', 'OPTIONS'],
    allowHeaders: [
      'Content-Type',
      'Authorization',
      'X-API-Key',
      'Mcp-Session-Id',
      'Accept',
      'MCP-Protocol-Version',
    ],
    exposeHeaders: ['Mcp-Session-Id', 'WWW-Authenticate'],
  });
  app.use('/mcp', mcpCors);
  app.use('/mcp/*', mcpCors);

  const mcpHandler = async (c: any) => {
    const user = await authenticateRequest(c);
    if (!user) {
      const origin = new URL(c.req.url).origin;
      return c.json(
        {
          jsonrpc: '2.0',
          error: {
            code: -32001,
            message: 'Unauthorized. Authenticate via OAuth or Bearer API key.',
          },
          id: null,
        },
        401,
        {
          'WWW-Authenticate': `Bearer resource_metadata="${origin}/.well-known/oauth-protected-resource"`,
        },
      );
    }
    return handleMcpRequest(c.req.raw, c.env, user);
  };

  app.all('/mcp', mcpHandler);
  app.all('/mcp/*', mcpHandler);

  app.route('/api', createApiRouter());

  // Fallback to Cloudflare Workers Static Assets (PWA)
  app.all('*', async (c) => {
    if (c.env.ASSETS) {
      return c.env.ASSETS.fetch(c.req.raw);
    }
    return c.text('Not Found', 404);
  });

  return app;
}

export { MoonCardsDO } from './do.js';

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const { pathname } = new URL(request.url);
    const isBackend =
      pathname === '/health' ||
      pathname === '/mcp' ||
      pathname.startsWith('/mcp/') ||
      pathname.startsWith('/api/') ||
      pathname.startsWith('/oauth/') ||
      pathname.startsWith('/.well-known/');

    if (isBackend) {
      const id = env.MOONCARDS_DO.idFromName('primary');
      return env.MOONCARDS_DO.get(id).fetch(request);
    }

    if (env.ASSETS) {
      return env.ASSETS.fetch(request);
    }
    return new Response('Not Found', { status: 404 });
  },
} satisfies ExportedHandler<Env>;
