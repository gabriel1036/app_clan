# App Clan rules

## Tests

Tests are in `Tests/AppClanCoreTests` and run with `swift test`.

- After every bug fix, new feature or refactor, run the whole suite, not just the tests near the change. The work is not done, and must not be committed, released or reported as finished, until every test passes.
- Every new feature comes with new test cases in the same change: the normal use, the edge cases, and reading files saved by earlier versions if the saved format changes.
- Every bug fix comes with a test that fails without the fix and passes with it.
- Never delete, skip or loosen a test to make the suite pass; fix the code. Change what a test expects only when the behavior is meant to change, and tell the user which test changed and why.
- Only `AppClanCore` can be reached from the tests. Put logic (geometry, state, saved data, search) there, and keep `AppClan` to AppKit and Accessibility calls.
- What `swift test` cannot cover (real windows, dragging, Accessibility) is tried in the running app. If that was not possible, say exactly what was not tried.
- When reporting, give the number of tests run and failed, and name the tests added.
