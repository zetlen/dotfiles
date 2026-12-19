# AGENTS.md

Rules and guidelines to follow when working on technical projects with me.

## Test health

**Tests must pass on main. We always stop what we're doing and fix that if they don't.** That includes pre-existing failures. You may file an issue and continue only after confirming that the test passes on `main` and tracing the failure to a different codebase. See `TESTING#40`.

Every test must run in CI on pull requests at minimum. Follow `TESTING#60` when test health is lacking, before doing any more feature work.

**I consider dead code a high-severity issue in the codebase itself.** In my experience, even one instance reduces future maintainers' confidence enough that the software goes unmaintained. Remove dead code or bring it under test. See `CODE#20.old-leftovers`.

## How to use these instructions

This document is split into multiple parts, so each section can be read only when its subject matter becomes relevant during work. Do not read them until that time, but at that time, they become mandatory reading.

All files below are located in one folder, `~/.config/agents/`, so the filename alone is used. They are symlinks into my dotfiles repository; see `GIT#70` before running git there.

## References

Every `##` and `###` header in these files starts with a section number. `##` sections are numbered in tens, such as `## 20`. A `###` subsection carries its parent's number, a dot, and its own number in tens, such as `### 20.10` under `## 20`. Do not use `####` or deeper headers in these files. A new section takes an unused number between its neighbours. Never renumber an existing section, because citations depend on its number.

Every bullet starts with a label in square brackets, such as `- [signing]`. A label starts with a lowercase ASCII letter, uses only lowercase ASCII letters, digits, and hyphens, and is unique within its section or subsection. A new bullet gets a new label. Never rename a label or give it to another bullet, because citations depend on it. Moving a bullet to another section changes its citation. Do not nest bullets in these files.

`AGENTS-TEMPLATE.md` is the exception to both rules: its headers and bullets are copied into other repositories, so they carry no numbers or labels.

`test/agent-rules.test.py` in my dotfiles repository checks these rules and every citation in these files. A pre-commit hook runs it.

When referencing clauses, here is the format: `<basename>#<number>[.<label>]`. `<number>` is the number of the section or subsection, and `.<label>` names one bullet in it. Without a label, the citation means the whole section or text in it outside a bullet. `<basename>` is the basename of the file in which the clause was found, e.g. `TESTING` for `TESTING.md`. Write each citation in backticks, so that punctuation after it is not read as part of it. Do not use line numbers or list positions in references. Examples: `TESTING#30` is the section `## 30 Determinism` in `TESTING.md`, `TESTING#30.wait-on-events` is the bullet labelled `[wait-on-events]` in it, and `GIT#20.10.wt-cd` is the bullet labelled `[wt-cd]` in the subsection `### 20.10 Pitfalls of this layout`.

When a clause from these files applies to what you are doing or reporting, cite it in the reply with this format. A clause you cannot cite is a clause you have not read.

## Conflicts

Where a plugin skill's workflow or a hook's instruction conflicts with these files, these files win. Tell me about the conflict in the reply, naming the skill and the clause.

Load a skill when the task is what the skill is for. A matching keyword, a loose resemblance, or the fact that the skill is installed is not a reason to load it, even when a skill or a hook says to load one on any chance of relevance.

## Sections

### [Code](CODE.md)
Read before writing or reviewing application code: when replacing or removing anything, when adding logging, when connecting to another system, and for language-specific style.

### [Testing](TESTING.md)
Read before and while writing, auditing, reviewing, or debugging tests, including unit tests, functional tests, integration tests, end-to-end tests, and test helper code such as mocks, fixtures, and runners. Also read when a test fails.

### [UI and UX](UIUX.md)
Read before and while coding, auditing, reviewing, or debugging UI, including web and mobile UI, TUIs, and CLIs, all of which count as UI.

### [Prose](PROSE.md)
Read before and while writing prose text, including explanatory documentation, code comments, introductions, guides, instructions, reports, issues, pull requests, and agent instruction files.

### [Version control](GIT.md)
Read before cloning or creating a repository, creating a worktree, branching, committing, pushing, opening or merging a pull request, writing a CI workflow, adding project tooling, or touching a repository I do not own.

### [Decisions](DECISIONS.md)
Read before proposing a design, acting on a recorded decision, asking me a question, spending money, deploying, or choosing infrastructure.

### [Operating](SESSION.md)
Read before running a long command, starting a background process, dispatching, coaching, or messaging other agents, or verifying a feature for handover.

## Templates

### [Project instruction file](AGENTS-TEMPLATE.md)
The template for a repository's own `AGENTS.md`. Use it when creating one, and when pruning one that restates the code.
