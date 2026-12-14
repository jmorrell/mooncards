import { useMemo } from 'react';
import { renderMarkdown } from '../lib/markdown.js';
import type { CardStyle } from '../../shared/core.js';

interface CardContentProps {
  content: string;
  cardStyle?: CardStyle;
  className?: string;
}

export function CardContent({ content, cardStyle = 'sans', className = '' }: CardContentProps) {
  const html = useMemo(() => renderMarkdown(content), [content]);
  const fontClass =
    cardStyle === 'serif'
      ? 'card-font-serif'
      : cardStyle === 'mono'
        ? 'card-font-mono'
        : 'card-font-sans';

  return (
    <div
      className={`markdown-body ${fontClass} ${className}`}
      dangerouslySetInnerHTML={{ __html: html }}
    />
  );
}
