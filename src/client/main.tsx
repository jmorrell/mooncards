import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './index.css';
import { App } from './App.js';

if ('serviceWorker' in navigator && import.meta.env.PROD) {
  window.addEventListener('load', () => {
    navigator.serviceWorker
      .register('/sw.js')
      .then(() => navigator.serviceWorker.ready)
      .then((reg) => {
        const assetUrls: string[] = ['/'];
        document.querySelectorAll('script[src], link[rel="stylesheet"][href]').forEach((el) => {
          const url = el.getAttribute('src') || el.getAttribute('href');
          if (url && url.startsWith('/')) assetUrls.push(url);
        });
        reg.active?.postMessage({ type: 'CACHE_URLS', urls: assetUrls });
      })
      .catch(() => {});
  });
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
