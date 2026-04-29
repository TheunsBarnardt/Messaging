# Notes for Human

Running list of observations made during development that are out of scope for the current task.

## Phase 0

- **GNU Make on Windows:** Installed via `winget install GnuWin32.Make` (v3.81). The binary is at `C:\Program Files (x86)\GnuWin32\bin\make.exe`. You may need to add this to your system PATH permanently. Chocolatey install failed due to a stale lock file at `C:\ProgramData\chocolatey\lib\995c915eb7cf3c8b25f2235e513ef8ca0c75c3e7` — removing that file and running `choco install make` from an elevated shell would install a newer version.

- **Dependabot config:** Consider enabling `security-updates` with daily interval for critical packages. Currently set to weekly for all ecosystems.

- **ESLint config references uninstalled packages:** `eslint.config.mjs` imports `@eslint/js` and `typescript-eslint` which aren't installed yet. This is intentional (config-only in Phase 0), but running `eslint` directly will fail until those deps are added.

- **pnpm version gap:** System Node.js is 20.19.5 but `.tool-versions` pins 20.11.1. Corepack handles pnpm version correctly, but Node version alignment should happen before Phase 5 (mobile client).
