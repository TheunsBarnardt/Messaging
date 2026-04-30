'use client';

import { useState } from 'react';
import Link from 'next/link';

import Avatar from '@/components/Avatar';
import { getApiClient, useAuthStore } from '@/lib/auth_store';

export default function SettingsPage() {
  const user = useAuthStore((s) => s.user);
  const setUser = useAuthStore((s) => s.setUser);

  const [displayName, setDisplayName] = useState(user?.display_name ?? '');
  const [busy, setBusy] = useState(false);
  const [savedAt, setSavedAt] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const r = await getApiClient().updateMe({ display_name: displayName.trim() || undefined });
      setUser(r.user);
      setSavedAt(Date.now());
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="flex-1 flex flex-col bg-[var(--wa-panel)] text-[var(--wa-text)]">
      <header className="px-5 py-4 border-b border-[var(--wa-divider)]">
        <h1 className="text-xl font-medium">Settings</h1>
      </header>

      <div className="flex-1 overflow-y-auto wa-scroll">
        <section className="px-5 py-6 flex flex-col items-center border-b border-[var(--wa-divider)]">
          <Avatar seed={user?.display_name ?? user?.phone_e164 ?? '?'} size={120} />
          <div className="mt-4 text-xl">{user?.display_name ?? user?.phone_e164}</div>
          <div className="text-sm text-[var(--wa-text-secondary)]">{user?.phone_e164}</div>
        </section>

        <form onSubmit={save} className="px-5 py-5 border-b border-[var(--wa-divider)] space-y-3">
          <label className="block">
            <span className="text-xs uppercase tracking-wide text-[var(--wa-accent)]">
              Display name
            </span>
            <input
              type="text"
              value={displayName}
              onChange={(e) => setDisplayName(e.target.value)}
              placeholder="Your name"
              maxLength={100}
              className="mt-2 w-full bg-transparent border-b border-[var(--wa-divider)] focus:border-[var(--wa-accent)] outline-none px-1 py-2"
            />
          </label>
          <div className="flex items-center gap-3">
            <button
              type="submit"
              disabled={busy}
              className="px-5 py-2 bg-[var(--wa-accent-dark)] hover:bg-[var(--wa-accent)] text-white rounded-full disabled:opacity-50"
            >
              {busy ? 'Saving…' : 'Save'}
            </button>
            {savedAt && Date.now() - savedAt < 4000 && (
              <span className="text-sm text-[var(--wa-accent)]">Saved.</span>
            )}
            {error && <span className="text-sm text-red-400">{error}</span>}
          </div>
        </form>

        <Link
          href="/app/devices"
          className="block px-5 py-4 border-b border-[var(--wa-divider)] hover:bg-[var(--wa-hover)]"
        >
          <div className="font-medium">Linked devices</div>
          <div className="text-xs text-[var(--wa-text-secondary)] mt-0.5">
            See where you're signed in. Revoke any device.
          </div>
        </Link>

        <Link
          href="/app/calls"
          className="block px-5 py-4 border-b border-[var(--wa-divider)] hover:bg-[var(--wa-hover)]"
        >
          <div className="font-medium">Call history</div>
          <div className="text-xs text-[var(--wa-text-secondary)] mt-0.5">
            All recent calls in your conversations.
          </div>
        </Link>

        <DataActions />
      </div>
    </main>
  );
}

function DataActions() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const refreshToken = useAuthStore((s) => s.refreshToken);
  const clear = useAuthStore((s) => s.clear);

  const exportData = async () => {
    setBusy(true);
    setError(null);
    try {
      const res = await fetch(
        `${process.env.NEXT_PUBLIC_API_URL ?? 'http://localhost:4000'}/api/v1/me/export`,
        {
          headers: {
            Authorization: `Bearer ${useAuthStore.getState().accessToken ?? ''}`,
          },
        },
      );
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const blob = await res.blob();
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `messaging-export-${new Date().toISOString().slice(0, 10)}.json`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  const deleteAccount = async () => {
    if (
      !confirm(
        'Permanently delete your account? This wipes your messages, devices, and identity keys. There is no undo.',
      )
    )
      return;
    if (!refreshToken) return;
    setBusy(true);
    try {
      const res = await fetch(
        `${process.env.NEXT_PUBLIC_API_URL ?? 'http://localhost:4000'}/api/v1/me/account`,
        {
          method: 'DELETE',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${useAuthStore.getState().accessToken ?? ''}`,
          },
          body: JSON.stringify({ refresh_token: refreshToken }),
        },
      );
      if (!res.ok && res.status !== 204) throw new Error(`HTTP ${res.status}`);
      await clear();
      window.location.href = '/';
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="px-5 py-4 space-y-3">
      <button
        onClick={exportData}
        disabled={busy}
        className="w-full text-left text-[var(--wa-accent)] hover:underline disabled:opacity-50"
      >
        Export my data (GDPR)
      </button>
      <button
        onClick={deleteAccount}
        disabled={busy}
        className="w-full text-left text-red-400 hover:underline disabled:opacity-50"
      >
        Delete my account
      </button>
      {error && <p className="text-sm text-red-400">{error}</p>}
    </div>
  );
}
