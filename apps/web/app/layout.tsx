import type { Metadata } from 'next';

import './globals.css';

export const metadata: Metadata = {
  title: 'CPF Messenger',
  description: 'Private, end-to-end encrypted messaging.',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
