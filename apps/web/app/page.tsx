import Link from 'next/link';

// Marketing landing page — Server Component (RSC) by default.
export default function HomePage() {
  return (
    <main className="min-h-screen flex flex-col">
      <header className="px-8 py-5 flex justify-between items-center bg-white shadow-sm">
        <h1 className="text-xl font-bold text-brand">CPF Messenger</h1>
        <Link
          href="/app"
          className="px-4 py-2 bg-brand text-white rounded-md text-sm hover:bg-brand-light"
        >
          Open app
        </Link>
      </header>

      <section className="flex-1 flex flex-col items-center justify-center px-6 text-center">
        <h2 className="text-5xl font-bold mb-4 max-w-2xl">
          Messages that stay between you and the people you trust.
        </h2>
        <p className="text-lg text-gray-600 max-w-xl mb-8">
          End-to-end encrypted by default. Available on iOS, Android, and the web.
        </p>
        <Link href="/app" className="px-6 py-3 bg-brand text-white rounded-md hover:bg-brand-light">
          Get started
        </Link>
      </section>

      <section className="px-8 py-16 bg-white grid md:grid-cols-3 gap-8 max-w-5xl mx-auto">
        <Feature title="End-to-end encrypted">
          Only you and the recipient can read your messages. Not even we can.
        </Feature>
        <Feature title="Available everywhere">
          Native apps for iOS and Android. A fast web client. All in sync.
        </Feature>
        <Feature title="Private by design">
          We collect the minimum needed to deliver messages. No ads. No tracking.
        </Feature>
      </section>

      <footer className="px-8 py-6 text-center text-sm text-gray-500">
        © {new Date().getFullYear()} CPF Messenger
      </footer>
    </main>
  );
}

function Feature({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div>
      <h3 className="font-bold text-lg mb-2">{title}</h3>
      <p className="text-gray-600 text-sm leading-relaxed">{children}</p>
    </div>
  );
}
