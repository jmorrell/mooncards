<script lang="ts">
  import type { MarkdownInline } from '../../shared/core.js';
  import MarkdownInlines from './MarkdownInlines.svelte';

  interface Props {
    nodes: MarkdownInline[];
  }

  let { nodes }: Props = $props();
</script>

{#each nodes as node, index (index)}
  {#if node.type === 'text'}
    {node.text}
  {:else if node.type === 'strong'}
    <strong><MarkdownInlines nodes={node.children} /></strong>
  {:else if node.type === 'em'}
    <em><MarkdownInlines nodes={node.children} /></em>
  {:else if node.type === 'strike'}
    <del><MarkdownInlines nodes={node.children} /></del>
  {:else if node.type === 'code'}
    <code>{node.code}</code>
  {:else if node.type === 'link'}
    <a href={node.url} target="_blank" rel="noopener noreferrer">
      <MarkdownInlines nodes={node.children} />
    </a>
  {:else if node.type === 'image'}
    <img src={node.url} alt={node.alt} loading="lazy" />
  {:else if node.type === 'line_break'}
    <br />
  {/if}
{/each}
