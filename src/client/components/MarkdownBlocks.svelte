<script lang="ts">
  import type { MarkdownBlock } from '../../shared/core.js';
  import MarkdownInlines from './MarkdownInlines.svelte';
  import MarkdownBlocks from './MarkdownBlocks.svelte';

  interface Props {
    blocks: MarkdownBlock[];
  }

  let { blocks }: Props = $props();
</script>

{#each blocks as block, index (index)}
  {#if block.type === 'paragraph'}
    <p><MarkdownInlines nodes={block.children} /></p>
  {:else if block.type === 'heading'}
    {#if block.level === 1}
      <h1><MarkdownInlines nodes={block.children} /></h1>
    {:else if block.level === 2}
      <h2><MarkdownInlines nodes={block.children} /></h2>
    {:else if block.level === 3}
      <h3><MarkdownInlines nodes={block.children} /></h3>
    {:else if block.level === 4}
      <h4><MarkdownInlines nodes={block.children} /></h4>
    {:else if block.level === 5}
      <h5><MarkdownInlines nodes={block.children} /></h5>
    {:else}
      <h6><MarkdownInlines nodes={block.children} /></h6>
    {/if}
  {:else if block.type === 'code_block'}
    <pre><code class={block.lang ? `language-${block.lang}` : undefined}>{block.code}</code></pre>
  {:else if block.type === 'blockquote'}
    <blockquote><MarkdownBlocks blocks={block.blocks} /></blockquote>
  {:else if block.type === 'bullet_list'}
    <ul>
      {#each block.items as item, itemIndex (itemIndex)}
        <li><MarkdownInlines nodes={item} /></li>
      {/each}
    </ul>
  {:else if block.type === 'ordered_list'}
    <ol start={block.start}>
      {#each block.items as item, itemIndex (itemIndex)}
        <li><MarkdownInlines nodes={item} /></li>
      {/each}
    </ol>
  {:else if block.type === 'table'}
    <table>
      <thead>
        <tr>
          {#each block.headers as header, headerIndex (headerIndex)}
            <th><MarkdownInlines nodes={header} /></th>
          {/each}
        </tr>
      </thead>
      <tbody>
        {#each block.rows as row, rowIndex (rowIndex)}
          <tr>
            {#each row as cell, cellIndex (cellIndex)}
              <td><MarkdownInlines nodes={cell} /></td>
            {/each}
          </tr>
        {/each}
      </tbody>
    </table>
  {:else if block.type === 'hr'}
    <hr />
  {/if}
{/each}
