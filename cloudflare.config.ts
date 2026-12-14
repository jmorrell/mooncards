import { bindings, defineConfig, defineWorker } from '@cloudflare/config';

const worker = defineWorker({
  name: 'mooncards',
  compatibilityDate: '2025-03-10',
  compatibilityFlags: ['nodejs_compat'],
  entrypoint: './src/worker/index.ts',
  observability: {
    enabled: true,
    logs: {
      enabled: true,
      invocationLogs: true,
    },
  },
  assets: {
    notFoundHandling: 'single-page-application',
    runWorkerFirst: ['/api/*', '/mcp', '/mcp/*', '/.well-known/*', '/oauth/*', '/health'],
  },
  env: {
    ASSETS: bindings.assets(),
    AI: bindings.ai(),
    DB: bindings.d1({
      id: '00000000-0000-0000-0000-000000000000',
      name: 'mooncards-db',
    }),
  },
});

export default defineConfig({ worker });
