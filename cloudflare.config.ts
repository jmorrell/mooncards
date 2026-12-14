import { bindings, defineConfig, defineWorker, exports } from '@cloudflare/config';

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
  exports: {
    MoonCardsDO: exports.durableObject({ storage: 'sqlite' }),
  },
  env: {
    ASSETS: bindings.assets(),
    AI: bindings.ai(),
    MOONCARDS_DO: bindings.durableObject({
      worker: 'mooncards',
      exportName: 'MoonCardsDO',
    }),
  },
});

export default defineConfig({ worker });
