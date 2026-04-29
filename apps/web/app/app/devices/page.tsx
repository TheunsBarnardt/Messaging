'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';

import type { DeviceSummary } from '@messaging/protocol';

import { getApiClient } from '@/lib/auth_store';

export default function DevicesPage() {
  const [devices, setDevices] = useState<DeviceSummary[] | null>(null);
  const [code, setCode] = useState<{ code: string; expires_at: string } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const load = async () => {
    setError(null);
    try {
      const r = await getApiClient().listDevices();
      setDevices(r.devices);
    } catch (e) {
      setError(String((e as Error).message));
    }
  };

  useEffect(() => {
    load();
  }, []);

  const revoke = async (id: string) => {
    if (!confirm('Sign this device out?')) return;
    setBusy(true);
    try {
      await getApiClient().revokeDevice(id);
      await load();
    } catch (e) {
      setError(String((e as Error).message));
    } finally {
      setBusy(false);
    }
  };

  const newCode = async () => {
    setBusy(true);
    setError(null);
    try {
      setCode(await getApiClient().createDeviceLink());
    } catch (e) {
      setError(String((e as Error).message));
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="max-w-2xl mx-auto p-6">
      <div className="flex items-center justify-between mb-6">
        <h1 className="text-2xl font-bold">Linked devices</h1>
        <Link href="/app" className="text-sm text-brand hover:underline">
          ← back
        </Link>
      </div>

      <section className="bg-white rounded-lg shadow-sm p-4 mb-6">
        <h2 className="font-semibold mb-3">Link a new device</h2>
        <p className="text-sm text-gray-600 mb-3">
          Generate a one-time code, then enter it on your other device's sign-in screen.
        </p>
        <button
          onClick={newCode}
          disabled={busy}
          className="px-4 py-2 bg-brand text-white rounded-md hover:bg-brand-light disabled:opacity-50"
        >
          Generate code
        </button>
        {code && (
          <div className="mt-4 p-4 bg-gray-50 border rounded-md text-center">
            <div className="text-3xl font-mono tracking-widest">{code.code}</div>
            <div className="text-xs text-gray-500 mt-2">
              expires {new Date(code.expires_at).toLocaleTimeString()}
            </div>
          </div>
        )}
      </section>

      <section className="bg-white rounded-lg shadow-sm">
        <h2 className="font-semibold p-4 border-b">Active devices</h2>
        {devices === null && <p className="p-4 text-sm text-gray-500">Loading…</p>}
        {devices?.length === 0 && (
          <p className="p-4 text-sm text-gray-500">No devices recorded yet.</p>
        )}
        {devices?.map((d) => (
          <div key={d.id} className="px-4 py-3 border-b last:border-b-0 flex items-center">
            <div className="flex-1">
              <div className="font-medium">{d.name ?? d.platform ?? 'Unknown device'}</div>
              <div className="text-xs text-gray-500">
                {d.platform ? `${d.platform} · ` : ''}
                {d.user_agent?.slice(0, 60) ?? ''}
              </div>
              <div className="text-xs text-gray-400 mt-1">
                last seen {new Date(d.last_seen_at).toLocaleString()}
              </div>
            </div>
            <button onClick={() => revoke(d.id)} className="text-sm text-red-600 hover:underline">
              Sign out
            </button>
          </div>
        ))}
      </section>

      {error && <p className="mt-4 text-sm text-red-600">{error}</p>}
    </main>
  );
}
