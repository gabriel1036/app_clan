# App Clan rules

## Tests

There are two sets, and both must pass:

- Unit tests in `Tests/AppClanCoreTests`, run with `swift test`.
- `TESTPLAN.md`: cases tried in the running app with real windows. Section 8 says which to run after a change, before merging and before a release. Cases marked T need a person: list them for the user. A case that was not run is reported as not run, never as passed.

- After every bug fix, new feature or refactor, run all unit tests, not just the tests near the change. The work is not done, and must not be committed, released or reported as finished, until every one passes, along with the cases section 8 of `TESTPLAN.md` asks for.
- Every new feature comes with new unit tests and new cases in `TESTPLAN.md` in the same change: the normal use, the edge cases, and reading files saved by earlier versions if the saved format changes.
- Every bug fix comes with a test that fails without the fix and passes with it.
- Never delete, skip or loosen a test to make the suite pass; fix the code. Change what a test expects only when the behavior is meant to change, and tell the user which test changed and why.
- Only `AppClanCore` can be reached from the tests. Put logic (geometry, state, saved data, search) there, and keep `AppClan` to AppKit and Accessibility calls.
- When reporting, give the number of tests run and failed, and name the tests added and the `TESTPLAN.md` cases run, failed and not run.
