<script lang="ts">
  import { parseMarkdown, type CardStyle } from '../../shared/core.js';
  import MarkdownBlocks from './MarkdownBlocks.svelte';

  interface Props {
    content: string;
    style?: CardStyle;
    class?: string;
  }

  let { content, style = 'sans', class: className = '' }: Props = $props();

  let doc = $derived(parseMarkdown(content));
</script>

<div class="markdown-body card-markdown card-font-{style} {className}" data-card-style={style}>
  <MarkdownBlocks blocks={doc.blocks} />
</div>
