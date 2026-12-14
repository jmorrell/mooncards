<script lang="ts">
  import { MoonStar } from 'lucide-svelte';
  import { api, ApiError } from '../lib/api.js';
  import type { UserProfile } from '../../shared/core.js';

  interface Props {
    initialized: boolean;
    onAuthenticated: (user: UserProfile) => void;
  }

  let { initialized, onAuthenticated }: Props = $props();

  let username = $state('');
  let password = $state('');
  let confirm = $state('');
  let loading = $state(false);
  let error = $state('');

  async function handleSubmit(event: SubmitEvent) {
    event.preventDefault();
    error = '';

    const trimmedUsername = username.trim();
    if (!trimmedUsername) {
      error = 'Please enter a username.';
      return;
    }
    if (!password) {
      error = 'Please enter a password.';
      return;
    }
    if (!initialized && password !== confirm) {
      error = 'Passwords do not match.';
      return;
    }

    loading = true;
    try {
      const res = initialized
        ? await api.login(trimmedUsername, password)
        : await api.setup(trimmedUsername, password);
      onAuthenticated(res.user);
    } catch (err) {
      if (err instanceof ApiError) {
        error = err.message || `Request failed (${err.status})`;
      } else {
        error = err instanceof Error ? err.message : 'Authentication failed';
      }
    } finally {
      loading = false;
    }
  }
</script>

<div class="min-h-svh flex items-center justify-center px-4 py-12 bg-white dark:bg-neutral-950">
  <div class="w-full max-w-sm">
    <div class="flex flex-col items-center text-center mb-8">
      <div class="size-14 rounded-2xl bg-green-50 dark:bg-green-950/50 border border-green-200 dark:border-green-900 flex items-center justify-center text-green-600 dark:text-green-400 mb-4">
        <MoonStar class="size-7" />
      </div>
      <h1 class="text-2xl font-bold tracking-tight text-neutral-900 dark:text-neutral-100">
        {initialized ? 'Sign in to Moon Cards' : 'Set up Moon Cards'}
      </h1>
      <p class="mt-1.5 text-sm text-neutral-500 dark:text-neutral-400">
        {initialized
          ? 'Your cards sync locally so you can study offline anywhere.'
          : 'Create your personal owner account. Public signup closes automatically afterward.'}
      </p>
    </div>

    <form
      onsubmit={handleSubmit}
      class="rounded-xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-6 shadow-sm flex flex-col gap-4"
    >
      {#if error}
        <div
          role="alert"
          class="text-sm text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/50 border border-red-200 dark:border-red-900 rounded-lg px-3 py-2"
        >
          {error}
        </div>
      {/if}

      <div>
        <label
          for="auth_username"
          class="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5"
        >
          Username
        </label>
        <input
          id="auth_username"
          type="text"
          bind:value={username}
          autocomplete="username"
          required
          class="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
        />
      </div>

      <div>
        <label
          for="auth_password"
          class="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5"
        >
          Password
        </label>
        <input
          id="auth_password"
          type="password"
          bind:value={password}
          autocomplete={initialized ? 'current-password' : 'new-password'}
          required
          minlength="6"
          class="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
        />
      </div>

      {#if !initialized}
        <div>
          <label
            for="auth_confirm"
            class="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5"
          >
            Confirm password
          </label>
          <input
            id="auth_confirm"
            type="password"
            bind:value={confirm}
            autocomplete="new-password"
            required
            minlength="6"
            class="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
          />
        </div>
      {/if}

      <button
        type="submit"
        disabled={loading}
        class="mt-1 w-full rounded-lg bg-green-600 hover:bg-green-700 text-white font-semibold py-3 text-sm transition-colors disabled:opacity-50"
      >
        {loading ? 'Please wait…' : initialized ? 'Sign in' : 'Create account'}
      </button>
    </form>
  </div>
</div>
