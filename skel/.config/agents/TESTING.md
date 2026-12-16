# Tests

Like any coding model, you likely have habits about tests that conflict with mine. These items are based on observations of the failure modes of LLM-authored tests. Most of them are variants of a consistent habit of asserting facts about the code itself, instead of about the behavior under test.

## 10 Assertions
- [no-code-shape] Never test for the presence of code you wrote or the organizational structure of source code.
- [no-derived] Do not test for derived properties of static values. If a list of regexes declared as a literal happens to have 5 items, do not assert that it has 5 items. That does not have a meaningful relationship to functionality.
- [no-removal-tests] When removing a feature, a UI element, or a code path, never add a test that checks it stays removed. Such a test pins a removal, not a behavior, and gets in the way of later changes. Delete the thing, then drop or narrow the existing assertions that relied on it.
- [one-place] A property is tested in exactly one place. When a unit test and an end-to-end case would assert the same thing, keep the unit test.
- [integration] An integration-level guarantee needs an integration test. A permission check, for example, is proven by a request that gets a 403. Asserting that a mock returns false proves only that the mock returns false.

## 20 Architecture
- [mock-growth] If the mocks and fixtures are growing faster than the tests, that is a sign that the testing methodology is flawed. Read the suite and judge whether it has outgrown its structure. Propose a restructuring when it has: introduce a dependency-injection container, replace fixtures with scratch services, or restructure the source so the implementation is testable without the scaffolding.
- [no-skip] A suite whose dependency is missing (a database, a browser, a binary) fails with instructions for providing it. It never skips.

## 30 Determinism

A test passes or fails by the code alone. Its result does not depend on how fast the machine is, the order the tests run in, what else runs on the machine, the user who runs it, or the shell it starts from. A test that fails one run in a thousand is a broken test, and it immediately loses signal. If a test cannot be deterministic, write a different test that is.

- [no-clock] No wall clock and no randomness in an outcome. Do not call `Date.now()`, a bare `new Date()`, `Math.random`, `randomUUID`, `randomBytes`, or their equivalents in a test. Use fixed instants, counter-based ids, and fake timers by default.
- [wait-on-events] Wait on the event, never on the clock. A test that needs something to have happened receives from a channel, awaits a promise or a wait group, or polls a condition with a bounded helper. It never sleeps for a fixed time. When timing is itself the thing under test, the clock line carries a comment saying so and the margin is generous.
- [prove-absence] Prove a thing did not happen by first finishing the work that could have done it, then looking.
- [nothing-outlives] Nothing outlives its test. Background work started by a test is awaited or cancelled before the test returns.
- [same-clock] Compare two times only when they come from the same clock.
- [hermetic] The machine and the shell stay out. Bind to port 0. Clear every environment variable the code reads before the run. Never depend on a user, a home directory, or a real network.
- [any-order] Tests pass in any order. Shuffle them. A test that overrides shared state restores it in a cleanup.
- [ui-waits] UI tests wait for interactions to complete through the framework's own waiting primitives, never through a fixed delay.

## 40 Failures

When a test fails, stop other work. Rerun the test only to diagnose the failure or verify a fix. Never skip a failing test.

- [base-branch] Run the failing test on the base branch to establish where it fails. If the base branch is different from `main`, check `main` too.
- [find-cause] Find the cause: a race, a timing assumption, shared state, nondeterministic input.
- [fix-or-issue] Fix the failure before continuing. You may file an issue with the analysis and continue only if you confirm that the test passes on `main` and trace the failure to a different codebase. Follow `GIT#50.foreign-repos` when filing.
- [whole-class] Fix the whole class in one pass. One flaky test means the suite has that class of problem. Sweep for every instance before closing the change.
- [no-rerun] Track down the cause of a suspected CI flake even if a diagnostic rerun passes.

## 50 Style
- [test-names] Tests are for humans. Suite and test names must be descriptive and free of jargon internal to the project. When that makes test names unreasonably long, put the shared context in the name of the parent describe block so the test names under it can stay short.

## 60 Test health

When you find gaps in test health, do this work in order. Fix failures on `main` first under `TESTING#40`.

- [run-in-ci] A test that no stage runs is dead code. Remove obsolete tests and make every remaining test run in CI on pull requests at minimum.
- [fix-bad-tests] Fix bad tests while the findings are fresh. Start with tests that cannot fail, restate the implementation, or depend on live data.
- [raise-coverage] Meet the project's coverage target if it has one. Cover the untested behaviors whose failure could cause data loss, bypass a guard, or break a supported workflow. Report any remaining gaps and why they can wait. Never add more complexity to mocks than to the tests they support. See `TESTING#20.mock-growth`.
- [check-ci-speed] Check CI for avoidable slowness and fix what you find.
- [resume-features] Resume feature work only after the preceding steps are done.

## 70 New work
- [new-behavior] New behavior that a user or caller can observe ships with the minimum additional test in the same change, and that test fails when the behavior breaks. Where an existing case fits, add assertions to it instead of creating a new case. A change with no observable behavior gets no new test.
