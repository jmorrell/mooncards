import { marked } from 'marked';
import DOMPurify from 'dompurify';

marked.setOptions({
  breaks: true,
  gfm: true,
});

export function renderMarkdown(md: string): string {
  const html = marked.parse(md || '', { async: false }) as string;
  return DOMPurify.sanitize(html, {
    ADD_TAGS: ['kbd'],
  });
}
