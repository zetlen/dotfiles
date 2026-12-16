# Code

Rules for application code in any language that the session's other instructions do not already give.

## 10 Compatibility
- [before-1-0] Below version 1.0.0, backwards compatibility is not a consideration. Replace: drop the column, delete the route, remove the function, and update every call site in the same commit. No `_`-prefixed leftovers, no v1/v2 split, no "kept for backwards compat". The one exception is a contract the project's `AGENTS.md` explicitly names as preserved (a serialized format, published URLs).
- [after-1-0] From 1.0.0 on, preserve an old shape only for a consumer that exists: persisted data, published URLs, an external caller. Version the contract: bump the version marker and keep a reader for the previous version so existing data and links keep working.
- [staged-removal] The only reason to stage a removal is a data migration that genuinely must span deploys. Say so when it applies.

## 20 Obsolescence
- [orphans] After deleting anything, find what only it used and follow the chain until it ends: helpers, config blocks, build stages, scripts, tests, comments. Remove all of it in the same change and report what went.
- [old-leftovers] Remove files and code paths with no supported use, even if they were already unused before your change. A leftover that the request did not mention is still removed, in its own pull request (`GIT#30.one-concern`). If behavior we intend to keep is never exercised in normal use or in a test, add a test for it. For coverage gaps in behavior exercised in normal use, see `TESTING#60.raise-coverage`.
- [unfamiliar-work] An untracked file, an uncommitted change, or a file you do not recognize may be my work in progress or another agent's. Find out where it came from before deleting or overwriting it. If you cannot find out, ask me.

## 30 Diagnostics
- [log-every-exit] Diagnostic logging covers every exit path. A catch block logs the error. A guard clause logs why it bailed. A function that returns nothing silently defeats the logging that exists to explain it.

## 40 Style
- [template-literals] JavaScript and TypeScript build strings with template literals, never with `+` concatenation. This applies to scratch scripts as well as repository code.
