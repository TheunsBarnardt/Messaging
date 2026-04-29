'use client';

import { useState } from 'react';

import { ApiClientError } from '@/lib/api';
import { getApiClient, useAuthStore } from '@/lib/auth_store';

export default function LoginPage() {
  const [phone, setPhone] = useState('');
  const [code, setCode] = useState('');
  const [stage, setStage] = useState<'phone' | 'code'>('phone');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const setSession = useAuthStore((s) => s.setSession);

  const requestOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setBusy(true);
    try {
      await getApiClient().requestOtp(phone);
      setStage('code');
    } catch (err) {
      setError(err instanceof ApiClientError ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  const verifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setBusy(true);
    try {
      const res = await getApiClient().verifyOtp(phone, code);
      setSession({
        accessToken: res.access_token,
        refreshToken: res.refresh_token,
        user: res.user,
      });
    } catch (err) {
      setError(err instanceof ApiClientError ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <main className="min-h-screen flex items-center justify-center px-6">
      <div className="w-full max-w-sm bg-white p-8 rounded-lg shadow">
        <h1 className="text-2xl font-bold mb-6 text-brand">Sign in</h1>

        {stage === 'phone' && (
          <form onSubmit={requestOtp} className="space-y-4">
            <label className="block">
              <span className="text-sm text-gray-700">Phone number</span>
              <input
                type="tel"
                value={phone}
                onChange={(e) => setPhone(e.target.value)}
                placeholder="+14155552671"
                className="mt-1 w-full border rounded-md px-3 py-2"
                required
                autoFocus
              />
            </label>
            <button
              type="submit"
              disabled={busy || !phone}
              className="w-full py-2 bg-brand text-white rounded-md disabled:opacity-50"
            >
              {busy ? 'Sending…' : 'Send code'}
            </button>
          </form>
        )}

        {stage === 'code' && (
          <form onSubmit={verifyOtp} className="space-y-4">
            <p className="text-sm text-gray-600">
              We sent a code to <span className="font-mono">{phone}</span>.
            </p>
            <label className="block">
              <span className="text-sm text-gray-700">Verification code</span>
              <input
                type="text"
                inputMode="numeric"
                maxLength={6}
                value={code}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))}
                className="mt-1 w-full border rounded-md px-3 py-2 font-mono tracking-widest"
                required
                autoFocus
              />
            </label>
            <button
              type="submit"
              disabled={busy || code.length < 6}
              className="w-full py-2 bg-brand text-white rounded-md disabled:opacity-50"
            >
              {busy ? 'Verifying…' : 'Verify'}
            </button>
            <button
              type="button"
              onClick={() => setStage('phone')}
              className="w-full text-sm text-gray-500"
            >
              Use a different phone
            </button>
          </form>
        )}

        {error && <p className="mt-4 text-sm text-red-600">{error}</p>}
      </div>
    </main>
  );
}
