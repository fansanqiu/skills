# Git workflow

Two branches are permanent, and every other branch exists only until its PR is merged.

`main` is the line that ships: what is on it has been released. `develop` is the
line that accumulates accepted work that has not shipped. Nothing distinguishes
them except that one has passed a release gate and the other has not.

The gate is the entire justification for the second branch. `develop` earns its
keep when "integrated but unreleased" is a state the project actually needs — a
release that ships a week of work at once, a staging environment that tracks
develop, a mobile app whose store review outlives its merge cadence. Without one
of those, `develop` is just a place where code waits without being verified, and
a single-branch model is the honest description of the project. More branches do
not add safety by themselves; they add a place for safety to be skipped.

## Day to day

Branch from `develop`, name the branch for the change, and open the PR against
`develop`:

```bash
git switch develop && git pull
git switch -c feat/invoice-export
# work, commit
git push -u origin feat/invoice-export
gh pr create --base develop --title 'feat(billing): export invoices as CSV'
```

Three rules apply to every PR:

- **The title is the commit.** Merges are squash-only, so the PR title is copied
  verbatim onto `develop` or `main`. Nothing rewrites it afterwards, which means
  the title decides what the log says for the next several years.
- **Titles follow `type(scope): summary`.** The types are `feat`, `fix`, `chore`,
  `docs`, `test`, `refactor`; the scope is optional; the colon and a space are
  required. Lowercase, always — `Fix:` and `FEAT:` fail on purpose, because a
  type set that drifts apart one capitalised title at a time stops being
  scannable.
- **A PR into `main` is a release** and is titled `release: <what ships>`. Every
  other title in the repo describes work; that one describes a version.

## What is actually enforced

Branch rules come from the repository ruleset on `main` and `develop`: no direct
pushes, no deletion, no force-push, and a pull request required to change either.
That layer is the only one that can stop a person or an agent from pushing
straight to a long-lived branch.

`pr-policy.yml` is a different kind of check and should be read as one. Its jobs
compare branch *names*. They never look at what a branch contains, and they
cannot see a push that never became a PR — push to `refs/heads/develop` directly
and every policy job still passes, because there is no PR to run them against.
The ruleset has no rule for branch provenance, which is the only reason the
workflow exists; treat it as a naming convention with a red X attached, not as a
boundary. The boundary is the ruleset.

Required status checks live in the same ruleset and refer to jobs by name:
`pr-title`, `main-only-from-develop`, `develop-not-from-main`, `require-linked-issue`
when enabled, plus `test` for a Node project or `build-and-test` for an iOS one.
Those names are a contract. Renaming a job silently un-requires it, and the
branch starts accepting PRs that never ran it — so a job is renamed only
together with the ruleset entry, and never in passing.

## After a merge

`on-merge.yml` runs on every merged PR:

- **Issues are closed.** A reference in the PR body — `Closes #12`, also `Fixes`
  and `Resolves` — closes the issue with a comment linking the PR. The reference
  has to be the whole line, optionally behind a `-` or `*` list marker, so that an
  issue mentioned inside a sentence is a mention and not a claim to resolve it.
  Numbers that point at pull requests, and issues already closed, are skipped.
- **The head branch is deleted** unless it is `main` or `develop`. There is no
  reuse of a merged branch; start the next change from a fresh one.
- **A release is cut** when the merge lands on `main`, and only then: a tag
  `v<version>` plus a release with generated notes. The version is read from
  `package.json` in a Node project, or from `MARKETING_VERSION` in the Xcode
  project for an iOS one — whatever number actually reaches users. No version
  source means no release, deliberately.

## Hotfixes

A fix that has to ship now still goes through `develop`: branch from `main`,
merge the fix into `develop`, then open the release PR `develop -> main`. The
extra hop is the point. A fix that lands only on `main` is a change the
integration branch never sees, and the next release quietly proposes to revert
it.

If the project would rather branch hotfixes straight off `main`, the line to
change is the `main-only-from-develop` job — allow `hotfix/*` alongside
`develop` — and the backport becomes the author's responsibility again. That is
a real trade, not a free one.

## Linked issues

`require-linked-issue` is off by default. It is a team convention rather than
something a repo needs to function, and it only pays for itself when issues are
an input surface — filed by users, triaged, then implemented — rather than notes
an author writes to themself. Enable it with the repository variable
`REQUIRE_LINKED_ISSUE=true`; nothing in the files changes.

When it is on, the reference must sit on a line of its own — `Closes #12`, or
`- Closes #12`. An inline mention inside a sentence is nearly always an example
or a related issue, and a check that cannot tell the difference teaches everyone
to ignore it.

## Working as an agent

- Branch from `develop`, and open the PR against `develop`.
- Title as `type(scope): summary`; `release: summary` for `develop -> main`.
- Do not push to `main` or `develop`, and do not force-push a branch with an open
  PR; the ruleset rejects both, and the rejection is not advisory.
- Read the ruleset and the required checks before assuming a red check is a
  flake. A missing check is not the same failure as a failing one: the first
  usually means the job name changed, the second means the code did.
