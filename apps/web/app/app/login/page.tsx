'use client';

import { useState } from 'react';

import { ApiClientError } from '@/lib/api';
import { getApiClient, useAuthStore } from '@/lib/auth_store';

export default function LoginPage() {
  const [phone, setPhone] = useState('');
  const [code, setCode] = useState('');
  const [stage, setStage] = useState<'phone' | 'code' | 'link'>('phone');
  const [linkCode, setLinkCode] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const setSession = useAuthStore((s) => s.setSession);

  const requestOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setBusy(true);
    try {
      await getApiClient().requestOtp(phone);
      setStage('code' as const);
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
      const res = await getApiClient().verifyOtp(phone, code, {
        device_name: deviceName(),
        platform: 'web',
      });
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

        {stage === 'link' && (
          <form
            onSubmit={async (e) => {
              e.preventDefault();
              setError(null);
              setBusy(true);
              try {
                const res = await getApiClient().redeemDeviceLink(linkCode, {
                  device_name: deviceName(),
                  platform: 'web',
                });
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
            }}
            className="space-y-4"
          >
            <p className="text-sm text-gray-600">
              Enter the 6-character code shown on your already-signed-in device.
            </p>
            <input
              type="text"
              value={linkCode}
              onChange={(e) => setLinkCode(e.target.value.toUpperCase())}
              maxLength={6}
              placeholder="ABC123"
              className="w-full border rounded-md px-3 py-2 font-mono tracking-widest text-center text-xl"
              required
              autoFocus
            />
            <button
              type="submit"
              disabled={busy || linkCode.length !== 6}
              className="w-full py-2 bg-brand text-white rounded-md disabled:opacity-50"
            >
              {busy ? 'Linking…' : 'Link this device'}
            </button>
            <button
              type="button"
              onClick={() => setStage('phone')}
              className="w-full text-sm text-gray-500"
            >
              Use phone instead
            </button>
          </form>
        )}

        {stage === 'phone' && (
          <button
            type="button"
            onClick={() => setStage('link')}
            className="w-full mt-4 text-sm text-brand hover:underline"
          >
            Already have an account? Link from another device
          </button>
        )}

        {error && <p className="mt-4 text-sm text-red-600">{error}</p>}
      </div>
    </main>
  );
}

function deviceName(): string {
  if (typeof window === 'undefined') return 'Web';
  const ua = navigator.userAgent;
  if (ua.includes('Chrome')) return 'Chrome on web';
  if (ua.includes('Firefox')) return 'Firefox on web';
  if (ua.includes('Safari')) return 'Safari on web';
  return 'Web';
}
