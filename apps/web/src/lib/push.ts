'use client';

import { getApiClient } from './auth_store';
import { VAPID_PUBLIC_KEY } from './config';

/**
 * Web Push (VAPID) registration.
 *
 * Flow:
 *   1. If `serviceWorker` and `PushManager` are available and a VAPID public
 *      key is configured, register `/sw.js`.
 *   2. Ask permission. If granted, subscribe with the VAPID public key.
 *   3. Upload the subscription JSON to the backend as the device's push_token.
 *
 * Limitations: VAPID public key must be set via `NEXT_PUBLIC_VAPID_PUBLIC_KEY`
 * at build time. The backend currently treats the push_token as opaque — a
 * web-push dispatcher (e.g. `web-push` Node lib via a small Elixir port) is
 * deferred to a follow-up phase.
 */
export async function registerWebPush(): Promise<PushSubscription | null> {
  if (typeof window === 'undefined') return null;
  if (!('serviceWorker' in navigator) || !('PushManager' in window)) return null;
  if (!VAPID_PUBLIC_KEY) return null;

  const reg = await navigator.serviceWorker.register('/sw.js');
  await navigator.serviceWorker.ready;

  const permission =
    Notification.permission === 'default'
      ? await Notification.requestPermission()
      : Notification.permission;
  if (permission !== 'granted') return null;

  let sub = await reg.pushManager.getSubscription();
  if (!sub) {
    sub = await reg.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: urlBase64ToUint8Array(VAPID_PUBLIC_KEY).buffer as ArrayBuffer,
    });
  }

  try {
    await getApiClient().registerPushDevice({
      platform: 'web',
      push_token: JSON.stringify(sub.toJSON()),
      app_version: '0.1.0',
      device_model: navigator.userAgent.slice(0, 100),
    });
  } catch (e) {
    console.warn('push: register failed', e);
  }

  return sub;
}

export async function unregisterWebPush(): Promise<void> {
  if (typeof window === 'undefined') return;
  if (!('serviceWorker' in navigator)) return;

  const reg = await navigator.serviceWorker.getRegistration();
  if (!reg) return;
  const sub = await reg.pushManager.getSubscription();
  if (!sub) return;

  try {
    await getApiClient().unregisterPushDevice(JSON.stringify(sub.toJSON()));
  } catch {
    // best-effort
  }
  await sub.unsubscribe();
}

function urlBase64ToUint8Array(b64: string): Uint8Array {
  const padding = '='.repeat((4 - (b64.length % 4)) % 4);
  const base64 = (b64 + padding).replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}
