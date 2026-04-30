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
    <main className="min-h-screen flex items-center justify-center px-6 bg-[var(--wa-panel)]">
      <div className="w-full max-w-sm bg-[var(--wa-panel-elevated)] p-8 rounded-lg shadow-2xl border border-black/30">
        <h1 className="text-2xl font-light mb-1 text-[var(--wa-text)]">Sign in</h1>
        <p className="text-sm text-[var(--wa-text-secondary)] mb-6">
          {stage === 'link'
            ? 'Use a code from another signed-in device.'
            : 'Verify your phone number to continue.'}
        </p>

        {stage === 'phone' && (
          <form onSubmit={requestOtp} className="space-y-4">
            <label className="block">
              <span className="text-xs uppercase tracking-wide text-[var(--wa-accent)]">
                Phone number
              </span>
              <input
                type="tel"
                value={phone}
                onChange={(e) => setPhone(e.target.value)}
                placeholder="+27..."
                className="mt-1 w-full bg-transparent border-b border-[var(--wa-divider)] focus:border-[var(--wa-accent)] outline-none px-1 py-2 text-base"
                required
                autoFocus
              />
            </label>
            <button
              type="submit"
              disabled={busy || !phone}
              className="w-full py-2.5 bg-[var(--wa-accent-dark)] hover:bg-[var(--wa-accent)] text-white rounded-full disabled:opacity-50 font-medium"
            >
              {busy ? 'Sending…' : 'Send code'}
            </button>
          </form>
        )}

        {stage === 'code' && (
          <form onSubmit={verifyOtp} className="space-y-4">
            <p className="text-sm text-[var(--wa-text-secondary)]">
              We sent a code to <span className="font-mono text-[var(--wa-text)]">{phone}</span>.
            </p>
            <label className="block">
              <span className="text-xs uppercase tracking-wide text-[var(--wa-accent)]">
                Verification code
              </span>
              <input
                type="text"
                inputMode="numeric"
                maxLength={6}
                value={code}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))}
                className="mt-1 w-full bg-transparent border-b border-[var(--wa-divider)] focus:border-[var(--wa-accent)] outline-none px-1 py-2 font-mono tracking-[0.4em] text-center text-2xl"
                required
                autoFocus
              />
            </label>
            <button
              type="submit"
              disabled={busy || code.length < 6}
              className="w-full py-2.5 bg-[var(--wa-accent-dark)] hover:bg-[var(--wa-accent)] text-white rounded-full disabled:opacity-50 font-medium"
            >
              {busy ? 'Verifying…' : 'Verify'}
            </button>
            <button
              type="button"
              onClick={() => setStage('phone')}
              className="w-full text-sm text-[var(--wa-text-secondary)] hover:text-white"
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
            <p className="text-sm text-[var(--wa-text-secondary)]">
              Enter the 6-character code shown on your already-signed-in device.
            </p>
            <input
              type="text"
              value={linkCode}
              onChange={(e) => setLinkCode(e.target.value.toUpperCase())}
              maxLength={6}
              placeholder="ABC123"
              className="w-full bg-transparent border-b border-[var(--wa-divider)] focus:border-[var(--wa-accent)] outline-none px-1 py-2 font-mono tracking-[0.4em] text-center text-2xl"
              required
              autoFocus
            />
            <button
              type="submit"
              disabled={busy || linkCode.length !== 6}
              className="w-full py-2.5 bg-[var(--wa-accent-dark)] hover:bg-[var(--wa-accent)] text-white rounded-full disabled:opacity-50 font-medium"
            >
              {busy ? 'Linking…' : 'Link this device'}
            </button>
            <button
              type="button"
              onClick={() => setStage('phone')}
              className="w-full text-sm text-[var(--wa-text-secondary)] hover:text-white"
            >
              Use phone instead
            </button>
          </form>
        )}

        {stage === 'phone' && (
          <button
            type="button"
            onClick={() => setStage('link')}
            className="w-full mt-4 text-sm text-[var(--wa-accent)] hover:underline"
          >
            Already have an account? Link from another device
          </button>
        )}

        {error && <p className="mt-4 text-sm text-red-400">{error}</p>}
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
