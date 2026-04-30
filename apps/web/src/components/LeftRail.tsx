'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';

import { useAuthStore } from '@/lib/auth_store';
import { useSocketStore } from '@/lib/socket_store';

import Avatar from './Avatar';

interface Props {
  onSignOut: () => void;
}

/**
 * Far-left vertical nav rail. Only entries we have working backends
 * for are shown. The placeholder slots from earlier (Status, Channels,
 * Communities) are gone because those features don't exist yet.
 */
export default function LeftRail({ onSignOut }: Props) {
  const conversations = useSocketStore((s) => s.conversations);
  const user = useAuthStore((s) => s.user);
  const pathname = usePathname() ?? '';

  const isChats = pathname === '/app' || pathname.startsWith('/app/c/');
  const isCalls = pathname.startsWith('/app/calls');
  const isDevices = pathname.startsWith('/app/devices');
  const isSettings = pathname.startsWith('/app/settings');

  return (
    <nav className="w-[70px] bg-[var(--wa-panel-elevated)] border-r border-[var(--wa-divider)] flex flex-col items-center py-3 text-[var(--wa-text-secondary)]">
      <div className="flex flex-col items-center gap-1">
        <RailLink
          href="/app"
          label="Chats"
          active={isChats}
          badge={conversations.length}
          icon={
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
              <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z" />
            </svg>
          }
        />
        <RailLink
          href="/app/calls"
          label="Calls"
          active={isCalls}
          icon={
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
              <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
            </svg>
          }
        />
      </div>

      <div className="flex-1" />

      <div className="flex flex-col items-center gap-1">
        <RailLink
          href="/app/devices"
          label="Linked devices"
          active={isDevices}
          icon={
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
              <rect x="2" y="3" width="20" height="14" rx="2" ry="2" />
              <line x1="8" y1="21" x2="16" y2="21" />
              <line x1="12" y1="17" x2="12" y2="21" />
            </svg>
          }
        />
        <RailLink
          href="/app/settings"
          label="Settings"
          active={isSettings}
          icon={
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
              <circle cx="12" cy="12" r="3" />
              <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z" />
            </svg>
          }
        />
        <button onClick={onSignOut} title="Sign out" className="block mt-1">
          <Avatar seed={user?.display_name ?? user?.phone_e164 ?? '?'} size={36} />
        </button>
      </div>
    </nav>
  );
}

interface BtnProps {
  href: string;
  label: string;
  icon: React.ReactNode;
  active?: boolean;
  badge?: number;
}

function RailLink({ href, label, icon, active, badge }: BtnProps) {
  return (
    <Link
      href={href}
      title={label}
      className={`relative w-12 h-12 rounded-lg flex items-center justify-center hover:bg-[var(--wa-hover)] ${
        active ? 'text-white bg-[var(--wa-hover)]' : ''
      }`}
    >
      {icon}
      {badge !== undefined && badge > 0 && (
        <span className="absolute -top-0.5 -right-0.5 min-w-[18px] h-[18px] px-1 text-[11px] rounded-full bg-[var(--wa-accent)] text-white flex items-center justify-center font-medium">
          {badge > 99 ? '99+' : badge}
        </span>
      )}
    </Link>
  );
}
