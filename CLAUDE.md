# CLAUDE.md

The full guide for agents working in this repository lives in **AGENTS.md** —
architecture, the traps that have already cost time here, and build notes. Read
it before making changes.

@AGENTS.md

## Non-negotiable, repeated here so they are never missed (1–3 repeat AGENTS.md; 4 lives here)

1. **Always follow the latest Flutter/Dart design patterns and conventions.**
   Look them up; do not work from memory of an older Flutter.

2. **NEVER take a screenshot unless you have asked and the user has explicitly
   said yes.** Full-screen, window, or any scripted equivalent. A capture of
   this machine can contain the user's private windows. No exceptions for
   "just checking whether it rendered" — ask the user to look instead.

3. **Don't run test campaigns on your own.** When you finish a change,
   re-verify the code you wrote, run `flutter analyze`, and then tell the user
   exactly what to test and how. Reading your diff and analysing are fine;
   launching the app to see what happens is not.

4. **Run `docs/preflight.md` before every push, and log every red CI or release
   run in its failure log** (add a checklist item if none would have caught it).

If this file and AGENTS.md ever disagree, AGENTS.md is the source of truth for
everything except these rules.
