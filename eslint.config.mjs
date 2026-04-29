import js from '@eslint/js';
import tseslint from 'typescript-eslint';

export default [
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: [
      'apps/web/**/*.{ts,tsx,js,jsx}',
      'apps/mobile/**/*.{ts,tsx,js,jsx}',
      'packages/**/*.{ts,tsx,js,jsx}',
    ],
  },
  {
    ignores: [
      'apps/api/**',
      '_build/**',
      'deps/**',
      'node_modules/**',
      'dist/**',
      '.next/**',
      '.expo/**',
      'coverage/**',
    ],
  },
];
