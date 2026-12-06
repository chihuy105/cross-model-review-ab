---
name: test-policy
description: Test policy for BuildAgent plans and fix briefs - UI files get no new tests and are gated by the analyzer plus a capture; non-UI logic gets unit tests patterned on an existing test file; test commands are scoped to the diff, never a whole suite; a repo rule that forbids tests wins. Load when composing any task that names a test command.
---

# Test Policy

A **UI file** is anything whose output is a rendered surface: `.tsx`/`.jsx`/`.vue` components, `.dart` widgets, CSS/SCSS/Tailwind, route or layout config.

- Never add a test file or test case for a UI file. UI is implemented directly and verified by the analyzer plus a capture.
- A UI change that breaks an existing test gets the minimal edit that makes it pass, or deletes the test when it only asserts the visual detail the change deliberately moved. Nothing beyond either.
- Non-UI logic (services, utils, reducers, parsers) gets unit tests as normal, patterned on an existing test file read this session.
- Test commands are scoped to the diff: `npx vitest related <changed files> --run`, explicit test paths, or the `flutter-unit-test` skill. Never a whole-suite command. A UI-only diff gets no test run; the type checker, the linter, and a capture are the gate.
- A repo whose `CLAUDE.md`/`AGENTS.md` forbids tests, freezes `test/`, or allows test runs only on explicit user request overrides all of the above: no test command in any task, no edit to an existing test, verification is analyzer plus capture.
