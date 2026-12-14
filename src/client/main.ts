import { mount } from 'svelte';
import './index.css';
import App from './App.svelte';

mount(App, { target: document.getElementById('root')! });

if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker
      .register('/sw.js')
      .then(() => navigator.serviceWorker.ready)
      .then((registration) => {
        const assetUrls: string[] = ['/'];
        document.querySelectorAll('script[src], link[rel="stylesheet"][href]').forEach((el) => {
          const url = el.getAttribute('src') || el.getAttribute('href');
          if (url && url.startsWith('/')) assetUrls.push(url);
        });
        registration.active?.postMessage({ type: 'CACHE_URLS', urls: assetUrls });
      })
      .catch(() => {});
  });
}
