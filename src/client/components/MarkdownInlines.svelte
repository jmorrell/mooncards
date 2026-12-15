<script lang="ts">
  import type { MarkdownInline } from '../../shared/core.js';
  import MarkdownInlines from './MarkdownInlines.svelte';

  interface Props {
    nodes: MarkdownInline[];
  }

  let { nodes }: Props = $props();

  function isSafeHttpUrl(url: string): boolean {
    return /^https?:\/\/[^/\\?#\s]/i.test(url);
  }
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
    {#if isSafeHttpUrl(node.url)}
      <a href={node.url} target="_blank" rel="noopener noreferrer">
        <MarkdownInlines nodes={node.children} />
      </a>
    {:else}
      <MarkdownInlines nodes={node.children} />
    {/if}
  {:else if node.type === 'image'}
    {#if isSafeHttpUrl(node.url)}
      <img src={node.url} alt={node.alt} loading="lazy" />
    {:else}
      {node.alt}
    {/if}
  {:else if node.type === 'line_break'}
    <br />
  {/if}
{/each}
