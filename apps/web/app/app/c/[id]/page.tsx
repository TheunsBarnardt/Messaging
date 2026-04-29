'use client';

import { useParams } from 'next/navigation';

import AppShell from '@/components/AppShell';

export default function ConversationPage() {
  const params = useParams<{ id: string }>();
  return <AppShell conversationId={params.id} />;
}
