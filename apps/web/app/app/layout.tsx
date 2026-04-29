'use client';

import { useEffect } from 'react';
import { usePathname, useRouter } from 'next/navigation';

import { useAuthStore } from '@/lib/auth_store';

/**
 * Client layout for the authed app section. Redirects to /app/login when
 * there's no session. Render children otherwise.
 */
export default function AppLayout({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const pathname = usePathname();
  const hydrated = useAuthStore((s) => s.hydrated);
  const accessToken = useAuthStore((s) => s.accessToken);

  useEffect(() => {
    if (!hydrated) return;
    const onLogin = pathname?.startsWith('/app/login');
    if (!accessToken && !onLogin) router.replace('/app/login');
    if (accessToken && onLogin) router.replace('/app');
  }, [hydrated, accessToken, pathname, router]);

  if (!hydrated) return <div className="p-8 text-gray-500">Loading…</div>;
  return <>{children}</>;
}
