import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { authenticateRequest } from './auth.js';
import { createApiRouter } from './api.js';
import { handleMcpRequest } from './mcp.js';
import { registerOAuthRoutes } from './oauth.js';
import type { Env } from './env.js';

export function createApp() {
  const app = new Hono<{ Bindings: Env }>();

  app.get('/health', async (c) => {
    try {
      await c.env.DB.prepare('SELECT 1').first();
      return c.json({ ok: true, service: 'moon-cards', time: new Date().toISOString() });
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

const app = createApp();
export default app;
