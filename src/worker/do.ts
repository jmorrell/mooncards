import { DurableObject } from 'cloudflare:workers';
import { createDoApp } from './index.js';
import { DurableObjectSqlStore, initSchema } from './sql.js';
import type { Env } from './env.js';

export class MoonCardsDO extends DurableObject<Env> {
  private readonly sql: DurableObjectSqlStore;
  private readonly app = createDoApp();

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.sql = new DurableObjectSqlStore(ctx.storage.sql);
    ctx.blockConcurrencyWhile(async () => {
      initSchema(this.sql);
    });
  }

  async fetch(request: Request): Promise<Response> {
    return this.app.fetch(request, {
      SQL: this.sql,
      AI: this.env.AI,
      ASSETS: this.env.ASSETS,
      AUTH_SECRET: this.env.AUTH_SECRET,
      MCP_API_KEY: this.env.MCP_API_KEY,
    });
  }
}
