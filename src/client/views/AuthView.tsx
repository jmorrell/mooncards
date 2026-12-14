import { useState, type FormEvent } from 'react';
import { Moon } from 'lucide-react';
import { api } from '../lib/api.js';
import type { UserProfile } from '../../shared/core.js';

interface AuthViewProps {
  initialized: boolean;
  darkMode: boolean;
  onAuthenticated: (user: UserProfile) => void;
}

export function AuthView({ initialized, darkMode, onAuthenticated }: AuthViewProps) {
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    setError('');
    if (!initialized && password !== confirm) {
      setError('Passwords do not match.');
      return;
    }
    setLoading(true);
    try {
      const res: unknown = initialized
        ? await api.login(username, password)
        : await api.setup(username, password);
      const user = (res as { user?: UserProfile }).user;
      if (!user) {
        throw new Error('Authentication failed');
      }
      onAuthenticated(user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Authentication failed');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-svh flex items-center justify-center px-4 py-12 bg-white dark:bg-neutral-950">
      <div className="w-full max-w-sm">
        <div className="flex flex-col items-center text-center mb-8">
          <div
            className={`grid size-12 place-items-center rounded-2xl mb-3 ${
              darkMode
                ? 'bg-neutral-100 text-neutral-900'
                : 'bg-neutral-900 text-white'
            }`}
          >
            <Moon className="size-6 fill-current" />
          </div>
          <h1 className="text-2xl font-bold tracking-tight text-neutral-900 dark:text-neutral-100">
            {initialized ? 'Sign in to Moon Cards' : 'Set up Moon Cards'}
          </h1>
          <p className="mt-1.5 text-sm text-neutral-500 dark:text-neutral-400">
            {initialized
              ? 'Your cards sync locally so you can study offline anywhere.'
              : 'Create your personal owner account. Public signup closes automatically afterward.'}
          </p>
        </div>

        <form
          onSubmit={handleSubmit}
          className="rounded-xl border border-neutral-200 dark:border-neutral-800 bg-white dark:bg-neutral-900 p-6 shadow-sm flex flex-col gap-4"
        >
          {error && (
            <div className="text-sm text-red-600 dark:text-red-400 bg-red-50 dark:bg-red-950/50 border border-red-200 dark:border-red-900 rounded-lg px-3 py-2">
              {error}
            </div>
          )}

          <div>
            <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
              Username
            </label>
            <input
              type="text"
              value={username}
              onChange={(e) => setUsername(e.target.value)}
              autoComplete="username"
              required
              className="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
              Password
            </label>
            <input
              type="password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              autoComplete={initialized ? 'current-password' : 'new-password'}
              required
              minLength={6}
              className="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
            />
          </div>

          {!initialized && (
            <div>
              <label className="block text-xs font-semibold uppercase tracking-wider text-neutral-500 dark:text-neutral-400 mb-1.5">
                Confirm password
              </label>
              <input
                type="password"
                value={confirm}
                onChange={(e) => setConfirm(e.target.value)}
                autoComplete="new-password"
                required
                minLength={6}
                className="w-full rounded-lg border border-neutral-300 dark:border-neutral-700 bg-white dark:bg-neutral-950 px-3 py-2.5 text-base focus:outline-none focus:ring-2 focus:ring-green-500/50"
              />
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="mt-1 w-full rounded-lg bg-green-600 hover:bg-green-700 text-white font-semibold py-3 text-sm transition-colors disabled:opacity-50"
          >
            {loading ? 'Please wait…' : initialized ? 'Sign in' : 'Create account'}
          </button>
        </form>
      </div>
    </div>
  );
}
