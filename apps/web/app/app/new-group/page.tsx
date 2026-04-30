'use client';

import { useState } from 'react';
import { useRouter } from 'next/navigation';

import { putConversation } from '@/lib/db';
import { getApiClient } from '@/lib/auth_store';
import { useSocketStore } from '@/lib/socket_store';

export default function NewGroupPage() {
  const router = useRouter();
  const refreshConvs = useSocketStore((s) => s.refreshConversations);

  const [name, setName] = useState('');
  const [phones, setPhones] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const create = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!name.trim()) {
      setError('Give the group a name.');
      return;
    }
    setBusy(true);
    try {
      const phoneList = phones
        .split(/[\n,]/)
        .map((s) => s.trim())
        .filter((s) => s.length > 0);

      // Look up each phone → user_id (best-effort).
      const memberIds: string[] = [];
      for (const phone of phoneList) {
        try {
          const res = await getApiClient().createDirectConversation(phone);
          memberIds.push(res.other_user.id);
        } catch {
          // skip unknown numbers — we'll surface a count after creation
        }
      }

      const r = await getApiClient().createGroup({
        name: name.trim(),
        member_ids: memberIds,
      });
      await putConversation({
        id: r.group.id,
        type: 'group',
        name: r.group.name,
        last_message_seq: r.group.last_message_seq,
        last_message_at: r.group.last_message_at,
      });
      await refreshConvs();
      router.push(`/app/c/${r.group.id}`);
    } catch (e) {
      setError((e as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="flex-1 flex flex-col bg-[var(--wa-panel)] text-[var(--wa-text)]">
      <header className="px-5 py-4 border-b border-[var(--wa-divider)] flex items-center gap-3">
        <button
          onClick={() => router.back()}
          className="text-[var(--wa-text-secondary)] hover:text-white"
          title="Back"
        >
          <svg
            width="22"
            height="22"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <line x1="19" y1="12" x2="5" y2="12" />
            <polyline points="12 19 5 12 12 5" />
          </svg>
        </button>
        <h1 className="text-xl font-medium">New group</h1>
      </header>

      <form onSubmit={create} className="flex-1 overflow-y-auto wa-scroll p-6 space-y-5 max-w-xl">
        <label className="block">
          <span className="text-xs uppercase tracking-wide text-[var(--wa-accent)]">
            Group name
          </span>
          <input
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Family"
            maxLength={100}
            className="mt-2 w-full bg-transparent border-b border-[var(--wa-divider)] focus:border-[var(--wa-accent)] outline-none px-1 py-2"
            autoFocus
          />
        </label>

        <label className="block">
          <span className="text-xs uppercase tracking-wide text-[var(--wa-accent)]">
            Members (one phone per line)
          </span>
          <textarea
            value={phones}
            onChange={(e) => setPhones(e.target.value)}
            placeholder="+27..."
            rows={6}
            className="mt-2 w-full bg-[var(--wa-input)] rounded-md p-3 text-sm focus:outline-none"
          />
          <span className="text-xs text-[var(--wa-text-secondary)] mt-1 block">
            Numbers must already have a CPF Messenger account. Unknown numbers are skipped.
          </span>
        </label>

        <div className="flex items-center gap-3">
          <button
            type="submit"
            disabled={busy || !name.trim()}
            className="px-5 py-2 bg-[var(--wa-accent-dark)] hover:bg-[var(--wa-accent)] text-white rounded-full disabled:opacity-50"
          >
            {busy ? 'Creating…' : 'Create group'}
          </button>
          {error && <span className="text-sm text-red-400">{error}</span>}
        </div>
      </form>
    </main>
  );
}
