<script lang="ts">
  import type { CardStyle } from '../../shared/core.js';
  import { renderMarkdown } from '../lib/markdown.js';

  interface Props {
    content: string;
    style?: CardStyle;
    class?: string;
  }

  let { content, style = 'sans', class: className = '' }: Props = $props();

  let html = $derived(renderMarkdown(content));
</script>

<div class="markdown-body card-font-{style} {className}" data-card-style={style}>
  {@html html}
</div>
