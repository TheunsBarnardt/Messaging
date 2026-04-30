'use client';

interface Props {
  /** Text used to derive initial + colour. Phone number or display name is fine. */
  seed: string;
  size?: number;
}

const COLOURS = [
  '#00a884',
  '#0088cc',
  '#7c3aed',
  '#e11d48',
  '#f59e0b',
  '#10b981',
  '#3b82f6',
  '#ec4899',
];

function colourFor(seed: string): string {
  let h = 0;
  for (let i = 0; i < seed.length; i++) h = (h * 31 + seed.charCodeAt(i)) >>> 0;
  return COLOURS[h % COLOURS.length]!;
}

function initialFor(seed: string): string {
  const trimmed = seed.replace(/^\+/, '').trim();
  if (!trimmed) return '?';
  const ch = trimmed[0];
  return /[A-Za-z]/.test(ch) ? ch.toUpperCase() : trimmed.slice(-2);
}

export default function Avatar({ seed, size = 40 }: Props) {
  return (
    <div
      className="flex items-center justify-center text-white font-medium select-none shrink-0"
      style={{
        width: size,
        height: size,
        borderRadius: '50%',
        background: colourFor(seed),
        fontSize: Math.max(11, Math.round(size * 0.4)),
      }}
    >
      {initialFor(seed)}
    </div>
  );
}
