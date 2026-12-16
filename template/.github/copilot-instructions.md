# Project instructions (read by every agent, including subagents)

Fill this in once. It saves credits on every run, because the agents no longer have to search for these facts.

## Commands
- Install: <e.g. npm ci>
- Build: <e.g. npm run build>
- Test (all): <e.g. npm test>
- Test (one file): <e.g. npx vitest run path/to/file.test.ts>
- Lint / type check: <e.g. npm run lint && npx tsc --noEmit>

## Project layout
- <src/...: what lives here>
- <tests/...: where tests go and how they are named>

## Conventions
- <language/framework versions>
- <naming, error handling, logging style>
- <things never to touch: generated files, migrations, vendor/>

## Required before any task is "done"
- Build passes, lint passes, related tests pass.
- No secrets, keys or tokens added to any file.
