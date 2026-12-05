---
name: setup-github-collab
description: Set up or complete a repo's GitHub collaboration layer — CI, PR title check, branch-source checks, PR template, local push guard, merge automation, branch rules, and agent rules in AGENTS.md or CLAUDE.md — choosing trunk or develop/main from the repo's own evidence, and filling only the roles no existing workflow already covers.
disable-model-invocation: true
---

# Setup GitHub Collaboration

This is a prompt-driven skill, not a deterministic script. `detect.sh` gathers facts; the judgements below are made by reading those facts, showing the evidence, and asking only where evidence cannot decide. It does not depend on `setup-matt-pocock-skills`: run it standalone. If that skill is installed later, the two write different files and do not collide.

The premise worth stating up front: a second long-lived branch is not a best practice. It is the price of a staging environment or a release gate. Without either, `develop` becomes a place where unverified code sits and nobody verifies it, so branch count rises and safety does not. That asymmetry — trunk chosen wrongly is visible and reversible, develop chosen wrongly is invisible and usually harmless — is why the default here is trunk and `develop` must be earned from evidence.

## 1. Explore

Run `detect.sh` from the repository you are setting up — it takes the current directory as the repository, with no path argument. It reads only and writes nothing. It returns one JSON object covering: `gh` (installed, authenticated, host), `repo` (is git, slug, exists, visibility, default branch, admin, contributor count), `branch_model` (suggested plus a list of evidence strings), `capabilities` (whether rulesets are enforceable, and why), `existing` (branches, workflow filenames, ruleset names, PR template, CODEOWNERS, `core.hooksPath`, `claude_md` and `agents_md`, `collab_section_file` naming whichever file carries the rules section, `claude_pointer` for the pointer section in `CLAUDE.md`, and a role scan), and `stack` (kind, evidence files, release marker).

The role scan is where the retrofit starts, and it is a candidate list rather than a verdict: `workflow_roles` names the files whose text matches each role, `merge_jobs` names which of the three merge actions some workflow performs, and `ci_trigger` says where the test workflow runs — `every-pr`, `release-prs-only`, `push-only`, or null when there is none. Each is a pattern match. Step 4 says what to confirm before trusting one.

Two facts beside the scan bound what it can see. The scan reads the working tree, so `repo.behind` says how far that tree is from `repo.compared_to` — the checked-out branch's upstream, else its namesake on `origin`, else the default branch. When it is above zero, a workflow can exist on the remote and be invisible here, and `git ls-tree -r <compared_to> -- .github/workflows` settles it before any role is called missing. Run the skill from the branch feature PRs target (`develop` under develop/main); a count taken against a different long-lived branch measures the gap between the two branches, not whether this tree is current. And `repo.default_branch` decides which native behaviour applies — GitHub closes linked issues for PRs merged into the default branch and not for others.

Then read `docs/agents/github-collab.md` if it exists. That file is this skill's memory from a previous run: prose for a human plus a fenced block for the machine. When present, treat every answered question as settled — do not re-ask the branch model or the CI tier — and reduce step 2 to a diff between the recorded decisions and current facts. A key the block lacks was never answered, usually because the file predates that question: ask it in step 3 and add the key on write.

When that file is absent but `docs/agents/git-workflow.md` exists, the repository has a written model anyway. Read it as corroboration rather than as settled decisions: it records the convention the team follows, not the choices this skill would have asked about. A repository fully configured without the state file is a first run, so the questions in step 3 still get asked — once, with the evidence you already have.

The fenced block carries decisions only, under fixed keys — [templates/github-collab.md](templates/github-collab.md) is the skeleton, so write those keys and no others. It deliberately does not record capabilities. A plan can be upgraded, a private repo can go public, someone can switch a ruleset off in the UI — a stored capability goes stale, and stale data is more dangerous than none because the next run trusts it instead of looking. Recompute facts on every run; persist only what a human chose.

The path is `docs/agents/` rather than the repo root because agents already look there for their configuration, next to the domain, issue-tracker, and triage-label files another skill writes.

Open the files `detect.sh` reported. A workflow named `ci.yml` may already run tests under a different shape; you are checking what exists, not guessing from names.

Stop here and report if any of these is true: `gh` is not installed (give the install command), `gh` is not authenticated (give `gh auth login`), or this is not a git repository (explain `git init` and `gh repo create`). Write no files in those cases. If the repo is local but has no GitHub remote, continue — files can still be written — but plan to skip every remote write and print the commands instead.

## 2. Report

State the branch-model verdict first, then a capability report, then the gap list. A verdict is not a word; it is a sentence someone can argue with, so it carries three parts: the conclusion, the evidence quoted as it came back, and the condition under which you would switch. Here is the shape, using a real case:

> Recommend trunk. `gh api repos/{owner}/{repo}/branches/develop` returned `404 Not Found`; no file under `.github/workflows/` contains both a `branches: [develop]` trigger and a deploy step; `commits?sha=main&since=<90 days ago>` shows a single distinct author. If you actually need an integrated-but-unreleased branch, say so and I will switch to develop/main — that adds `on-merge.yml` and `docs/agents/git-workflow.md`.

Quote the evidence literally. "No deployment on develop" is a conclusion; `404 Not Found` and the absence of a `branches: [develop]` line are evidence. A verdict missing any of the three parts forces the user either to accept blind or to reject blind.

The evidence hierarchy decides how much you speak. A workflow that deploys on push to `develop`, or an `environment` that `develop` triggers, is strong evidence for develop: decide, show the evidence, do not ask. A `develop` branch with commits in the last 90 days and at least two authors is a recommendation: offer it once, in one question. A `develop` branch with no commits in 90 days means trunk, and you say plainly that the branch looks abandoned — but deleting it is the user's call and never yours. No `develop` at all means trunk. A `develop` that exists but whose activity could not be measured — there is no remote to ask — is not the abandoned case: say the branch is present and its activity is unmeasured, and ask, because a repository that keeps one locally usually has a reason. One rule outranks all of these: if the user states the branch model directly, take it. Say in one line what their choice buys or costs, then proceed — the verdict exists to save them a decision, never to overrule one they have already made.

The capability report is short and factual: whether rulesets are enforceable, based solely on `GET /repos/{owner}/{repo}/rulesets` returning 200 or 403, stated as in `Enforcement: available — GET /repos/{owner}/{repo}/rulesets returned 200`. A 200 there means the repository's plan allows rulesets; it does not mean this account can set one, because a public repository answers that endpoint for anyone who can read it. Pair the two: at `admin: false`, say `Enforcement: available on this repository — not from this account`, and expect the printed commands to come back 403. At `admin: true` with a 403, the plan is the limit rather than the account — say `Enforcement: unavailable — this repository's plan has no rulesets or branch protection`, and quote the API message, which is usually the upgrade path. When the endpoint was never called, write `Enforcement: unmeasured — no remote to ask` and stop there: unmeasured is not the same claim as unavailable, and the next step differs. Do not infer the plan. That endpoint's answer covers branch protection and required status checks too, because the plan threshold for all three is identical, whereas `.plan.name` is an object whose values GitHub never enumerates and which reads as legacy strings like `"Medium"`. For everything else — environment reviewers, auto-merge — do not predict. Try the call at write time and report what came back.

When the capability report says enforcement is unavailable, say what that changes: the files are still complete, but merges are held by discipline and the local hook only. A user who believes a gate exists but does not is worse off than one who knows there is none.

End the report with the gap list: which of the five roles are already covered and by which file, which files would be created, and which existing files would be left alone or shown as a diff.

## 3. Ask

Ask only what `detect.sh` cannot prove and the state file does not already record:

- **CI tier.** Whether CI can run is a fact; whether it is worth running is a trade-off. Lay out the cost when you ask: standard runners on a public repo are free; a private repo includes $12/month on Free and $18/month on Pro/Team; macOS minutes cost about ten times Linux. Then let them choose the tier, or skip CI — and recommend the first, which is what the template ships. Release-PRs-only is a second tier that exists only under develop/main; a single-branch repo has no release PRs, so do not offer it there. The tier and the tests role have to agree: under release-PRs-only, a workflow that runs on PRs into `main` covers the role, and writing an every-PR workflow would override a decision the team made about cost. Say which one you are keeping.
- **Stack preset** when `detect.sh` is ambiguous between a Node project and an iOS project, or sees neither.
- **`require-linked-issue`**, offered off by default with one line of reasoning, and only raised if issues are plausibly an external input surface.
- **Where the agent rules live** — `agents-md`, `claude-md` or `none`, as step 4 defines them. Recommend `agents-md`: `AGENTS.md` is read by Codex, Cursor and most other agents, and the `CLAUDE.md` pointer brings Claude Code to the same file, so every agent follows one copy. Offer `claude-md` as the fit for a team that uses Claude Code alone and wants one file instead of two. State what already exists from `existing.claude_md`, `existing.agents_md` and `existing.collab_section_file`, because an existing rules section in the other file turns the choice into a move.
- **Permission to execute remote writes**, which defaults to no (step 5).

Do not ask what the evidence already answers. Do not ask the branch model when strong evidence settled it, and never re-ask anything the state file records. Do not ask about visibility, default branch, package manager, contributor count, or which workflows exist — those are facts you can read. Do not ask whether you may overwrite a file: the answer is always no.

## 4. Draft

List every role, say covered or missing, and name the file that covers it or will. A role is satisfied by whatever already does the job; the templates fill a gap, they are not a checklist to reproduce.

| Role | Template | Covered when |
|---|---|---|
| title | [pr-title.yml](templates/pr-title.yml) | a pull request workflow applies a format to the title and re-runs on `edited` |
| branch source | [pr-policy.yml](templates/pr-policy.yml) | a workflow compares the head ref with a long-lived branch, in each direction the model needs |
| tests | [ci-node.yml](templates/ci-node.yml) or [ci-ios.yml](templates/ci-ios.yml) | a workflow runs the suite or the linter on PRs at the chosen tier — every PR, or release PRs only when that is the tier |
| merge | [on-merge.yml](templates/on-merge.yml) | each of the three actions happens — in a workflow, natively, or through a setting |
| agent rules | [agent-rules.md](templates/agent-rules.md) | the `## GitHub collaboration` section sits in the file the chosen layout names and nowhere else; under `agents-md`, `CLAUDE.md` also carries the `## Agent instructions` pointer |

Coverage comes from three places, and the scan sees only the first. A workflow does the job; GitHub does it natively; or a repository setting does it. Closing linked issues is native for PRs merged into the default branch, so under develop/main it is native only when `develop` is the default — when `main` is the default, a workflow is needed. Deleting the merged head branch is native when `delete_branch_on_merge` is true, and the setting is why the template's own job exists: it also deletes `develop` when that branch merges into `main`. Name the source for every covered role; "covered" without a source is the claim this step exists to prevent.

The agent-rules role is the one whose coverage lives inside files the repository already edits, and it is the role that carries the setup to people who do not use git: they ask for the change in plain language, and the rules are what keep the agent that performs it on a branch with a PR instead of a push to `develop`. Where the rules live is the user's choice from step 3, recorded as `agent_rules`; whichever layout it is, the rules exist in one file only.

- `agents-md` — `AGENTS.md` holds the rules; create it when absent, otherwise add or update the section in place. `CLAUDE.md` holds only the pointer below, never the rules; create it when absent, otherwise add or update the `## Agent instructions` section in place. The pointer exists because Claude Code reads `CLAUDE.md` and not `AGENTS.md`.
- `claude-md` — `CLAUDE.md` holds the rules, added or updated in place, and `AGENTS.md` is neither created nor touched.
- `none` — the role is deliberately off; record it under "Deliberately off" and write nothing.

In every layout, update an existing section in place and keep the surrounding sections and whatever the maintainer added. Before writing, read both files for branch or merge rules under another heading, in any language — a hand-written `## 分支与合并流程` is the same rules under a name the scan cannot match. Report each one with its file and heading, then list every point where it contradicts the new section — one line each, quoting both sides — and ask which to keep. The answer goes into the new section, since it ends by taking precedence over other git instructions in the repository; a stricter hand-written rule the user keeps is written into the matching step, not left only where it was. Leave the hand-written text itself alone unless the user says to remove it. The heading grep in criterion 8 cannot see this kind of copy, so only this list will surface it. When `existing.collab_section_file` names the file the layout does not use — a repository that kept its rules in `CLAUDE.md` and now chose `agents-md`, say — moving the section is a rewrite of existing content: show the move as a diff, and do it only on the user's yes. Without that yes, leave the section where it is and report the layout as not applied.

Look out for a matched file that cannot fail: if its failure path prints an `::error::` and then exits 0, GitHub marks the step green, because a step is judged by its exit code. That role is not covered, and the file is reported as a defect rather than replaced — name the file, the line and the missing `exit 1`, and let the user fix it or authorize a second check under a different job name. Writing a parallel check silently is how a repository ends up with two title checks and learns to ignore both.

Open each candidate before calling its role covered: read the trigger, the condition, and the command. The scan matches text, and a file can match without doing the job — a merge workflow that mentions `PR_TITLE` in order to format a commit is not a title check, and a suite that runs only on PRs into `main` gates releases and nothing else. A false "covered" is worse than a conflict, because nothing later prompts anyone to look again. A false "missing" costs one file.

Baseline files under either model: `.github/pull_request_template.md` from [templates/pull_request_template.md](templates/pull_request_template.md), and `.githooks/pre-push` from [templates/pre-push.sh](templates/pre-push.sh), a hook that reads the refs being pushed and refuses a direct push to a long-lived branch.

For iOS, the runner image, Xcode version, scheme and simulator destination are facts about the project, not defaults: copy them from an existing workflow when there is one, and ask when there is not. A generated job pinned to an older image cannot build a project whose deployment target is newer than that image, and the failure looks like the project's fault.

Develop/main adds `docs/agents/git-workflow.md` from [templates/git-workflow.md](templates/git-workflow.md).

Partial coverage is the common case, and it gets a partial file rather than a duplicate. Copy the template and delete the jobs already covered: `pr-policy.yml` written for a repository that checks `main <- develop` but not `develop <- main` keeps only `develop-not-from-main`; `on-merge.yml` written where `merge_jobs` already has `delete-head-branch` keeps the other two. Say which jobs you dropped, so the next reader knows the file is deliberately short.

`pr-policy.yml`'s three branch jobs — `main-only-from-develop`, `develop-not-from-main`, `require-linked-issue` — compare branch-name strings and are therefore nominal checks, not a security boundary; say that when you present them.

The PR template is four lines on purpose: an optional closing reference, a one-sentence summary, how it was verified, and known limitations. The `Closes #` line is a prompt to delete when there is no issue — it sits there because a closing reference has to occupy a line of its own to count as one, not because every PR has one. The usual four-section template is ceremony on a one-person project — "what changed" written for yourself carries no information you did not already have. The verification line stays because it is the only place that will later contradict you.

`on-merge.yml` is three jobs doing what GitHub does natively once you have a second long-lived branch: close issues when `develop` is merged, delete the merged head branch while sparing `develop` and `main`, and tag plus release when `main` is merged. Every one of these is free in trunk, which is the real reason they only appear here. The deletion job exists because `delete_branch_on_merge` cannot express "except these two names".

For any target file that already exists, show a diff or a "would be left as is" line. Never overwrite. An existing `ci.yml` that runs something other than lint and test is a conflict rather than a pass: say what it does and offer the template's job beside it, because criterion 1 otherwise goes green on a file that gates nothing. A hand-written `docs/agents/git-workflow.md` is the same case: leave it, report the conflict, and count criterion 6 as satisfied by its existence while saying the skill did not write it.

## 5. Write

Substitute the five placeholders, and only these five, all defined inside `templates/`:

| Placeholder | Meaning |
|---|---|
| `__PROJECT__` | Xcode project name, without the `.xcodeproj` suffix |
| `__SCHEME__` | Xcode scheme name |
| `__PKG_MANAGER__` | `pnpm`, `npm`, or `yarn` |
| `__BRANCHES__` | protected long-lived branch refs, space-separated: `refs/heads/main`, plus `refs/heads/develop` under develop/main |
| `__BASE__` | the branch every task starts from and every feature PR targets: `main` under trunk, `develop` under develop/main |

Repository identity is never a placeholder: use `${{ github.repository }}` and `${{ github.repository_owner }}` inside workflows and never a literal `owner/repo`. After writing, grep each written file for the tokens above and confirm zero hits; a leftover token is a broken workflow, not cosmetic noise.

The commit-type list inside `pr-title.yml` is content, not a placeholder. When the repository already documents its own set — `ci`, `perf`, `build`, or a different order — use that set instead of the template's, and say which one you took. A new title check that rejects a type the project has been using is a regression dressed as a gate.

[agent-rules.md](templates/agent-rules.md) is written as a section in the file the `agent_rules` layout names, never as a file of its own, and it is the one written artifact whose reader is an agent rather than a human. Its reader is an agent working for someone who may not use git, so it is a procedure in task order — start, submit, clean up, undo — with the exact command at each step, because every step an agent gets right only from its own git knowledge is a step a weaker agent gets wrong. Verification on two repositories found each of these failing when the rules said only what to do and not how: a fresh clone with no push guard, a branch cut from a stale local base, unrelated changes swept into a commit by `git add -A`, a conflict discovered only by the PR, and no way back from a merged mistake except `reset`.

`__BASE__` sets the base. Under develop/main, also add the release line to the pull request section — releases are PRs from `develop` to `main` titled `release:`, merged with a merge commit — and use the repository's own type set in the title example, the same set `pr-title.yml` enforces. A rules file that demands a prefix the title check rejects is worse than none. When `.githooks/` belongs to the repository rather than this skill and something else installs it — a `prepare` script, for instance — keep the hooksPath step anyway: that installer only runs when someone runs it. When the stack has lint and test commands, name them in the submit section exactly as the CI workflow runs them, so the local check and the PR check are the same check. When a linked issue is required — `require_linked_issue: true`, or an existing check that fails without one — make the `Closes #<n>` line mandatory in the pull request section, and add that when no issue exists the agent opens one with `gh issue create` describing the change first. A revert PR needs one too.

Write the section in the repository's documentation language. A repository whose docs and commit subjects are in Chinese gets the section in Chinese, with the commands and headings kept verbatim — `## GitHub collaboration` stays English because it is the marker `detect.sh` and criterion 8 search for. The person reading the agent's explanations is the one who speaks that language, and an agent mirrors the language of the instructions it was given.

Keep the section pointing at `docs/agents/github-collab.md` rather than restating the branch model in it: one copy of a decision, or the two drift and the agent follows the stale one. Where a hand-written section already gives a stricter instruction for the same step — a check that the branch carries only its own commits, say — keep that instruction's substance in the new step rather than dropping it, and say so in the report.

Under `agents-md`, `CLAUDE.md` gets this pointer and nothing else about collaboration:

```markdown
## Agent instructions

Project rules for agents live in `AGENTS.md`; read it before changing code,
branches, CI or merge settings.
```

When `CLAUDE.md` does not exist, create it with just this section. When it exists and `existing.claude_pointer` is false, append it. When `existing.claude_pointer` is true, check which form it is: an `@AGENTS.md` import line already makes Claude Code load the rules, so write nothing; an `## Agent instructions` section gets its body replaced in place. Everything else in the file stays untouched.

Remote writes are printed, not performed, unless the user explicitly authorized them in step 3. That default exists because `gh api` PATCH and POST calls change settings for every collaborator and are not visibly reversible inside a "set up my repo" request. Print the commands so they can be pasted, with `{owner}/{repo}` resolved from `detect.sh`'s `repo.slug`. `${{ github.repository }}` is an Actions expression and a shell pastes it literally, so it belongs inside a workflow file and nowhere else. When `repo.slug` is null there is nothing to resolve — leave the literal `{owner}/{repo}` in the command and say that `gh repo create` comes first. Inventing an owner is worse than a token the user is told to fill.

One write is local and safe to perform without asking: setting `core.hooksPath` to `.githooks` so the pre-push guard actually runs. It is per-clone and reversible with one command, and without it the hook file is inert — a guard nobody installed. Run `chmod +x .githooks/pre-push` in the same breath: a hook without the executable bit is just as inert, and the failure is silent. In a repo that already points `core.hooksPath` somewhere else, do not repoint it; report the collision and let the user merge the hook into their existing directory.

The three settings and their reasons: the merge method, `delete_branch_on_merge`, and a ruleset protecting the long-lived branches with `required_approving_review_count: 0`, so a solo maintainer still needs a PR but not a second person.

The merge method depends on the branch model. Under trunk, squash-only makes the PR title the commit subject, which is what `pr-title.yml` is formatting. Under develop/main, the release PR from `develop` to `main` has to be a merge commit: squashing it discards the common ancestor, and every later sync between the two branches has to replay commits instead of fast-forwarding. Allow both methods and state the convention — squash for feature PRs into `develop`, merge commit for the release. No GitHub setting enforces that per branch, so it is a convention the ruleset and the branch checks back up, not a gate. A repository that already allows a method and depends on it is working as designed; report that instead of printing a change.

`delete_branch_on_merge` is true under trunk and false under develop/main, because the setting also deletes the head branch, and `develop` is a head branch when it merges to `main`. A repository that leaves it true and compensates elsewhere — recreating `develop` after a release, for instance — is also working as designed. Print a setting command only when the current value differs from the recommendation, and when something depends on the current value, say what depends on it before the command so the user can decide.

That ruleset payload is the one artifact with no template behind it, so print it in full rather than describing it:

```bash
cat > /tmp/ruleset.json <<'JSON'
{
  "name": "protect-long-lived-branches",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["refs/heads/main"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "pull_request",
      "parameters": { "required_approving_review_count": 0,
                      "dismiss_stale_reviews_on_push": false,
                      "require_code_owner_review": false,
                      "require_last_push_approval": false,
                      "required_review_thread_resolution": false } }
  ]
}
JSON
gh api -X POST repos/{owner}/{repo}/rulesets --input /tmp/ruleset.json
```

Under develop/main, add `"refs/heads/develop"` to `conditions.ref_name.include`. Leave `enforcement` at `active`: an evaluate-mode ruleset reports what it would have blocked and blocks nothing, which reads like protection and is not.

When `existing.rulesets` already lists `protect-long-lived-branches`, a POST returns 422 on the duplicate name. Print the GET-then-PUT pair from step 7 instead, and say that a PUT replaces the ruleset rather than merging into it — every field the repository already set, including allowed merge methods and required checks, has to be carried into the payload or it disappears.

If `detect.sh` reports `admin: false`, write the files anyway and skip every remote write; treat `admin: null`, which means it was never probed, the same way. Reporting "not permitted" and "not configured" as one failure makes a complete local result look like a broken setup.

Then write `docs/agents/github-collab.md`: prose describing the chosen model, the items deliberately left off and why, and the fact that a rerun only fills gaps, followed by the fenced block described in step 1. On a rerun, update the decisions that changed and leave the rest of the prose alone; regenerating the file from scratch would erase whatever the maintainer added. One exception: a statement this skill wrote that current facts now disprove — a "known gap" whose defect a later commit fixed — is removed, because a stale gap sends the next reader to fix what already works. Remove only that statement, and only with the evidence in hand: name the commit or the file and line that disproves it, and list the removal in the report.

When a remote write runs and fails, report the status code and the response body verbatim. `403` with a plan message and `422` with a validation message are different problems, and paraphrasing them into "permission denied" throws away the only part that identifies the fix.

## 6. Verify

All eight must pass before you report success. A criterion that ran and failed is a failure, not a caveat. A criterion that could not run is SKIP with the reason stated — no remote, or a branch model the criterion does not apply to — never passed, and never counted as a failure. What is not allowed is marking a criterion passed that was not run.

1. Every role is filled — title, tests and merge from a written file, an existing workflow, a native behaviour or a repository setting; agent rules from the `## GitHub collaboration` section in the file the layout names, or recorded as off under `none`; branch source under develop/main — and both baseline files are in place: `.github/pull_request_template.md` and `.githooks/pre-push`. A missing role or a missing baseline file is a failure, and so is a role marked covered without naming the source that performs it.
2. Every written YAML file parses, and `sh -n .githooks/pre-push` passes. Use whatever parser the machine has — `ruby -ryaml`, `python3` with PyYAML, or `yq` — and name the one you used; a parse error is a failure whichever tool reports it. When no YAML was written, this criterion is SKIP with that reason.
3. No placeholder token remains in any written file.
4. `docs/agents/github-collab.md` exists and its fenced block parses.
5. If `core.hooksPath` was set, `git config core.hooksPath` prints `.githooks`.
6. Under develop/main, merge automation is covered — `on-merge.yml`, or an existing workflow whose jobs perform all three actions — and `docs/agents/git-workflow.md` exists.
7. If a ruleset was created, `GET /repos/{owner}/{repo}/rulesets` lists its name.
8. The rules section exists once, in the file the layout names, and names the base branch the model uses: `grep -c "origin/<base>" <file>` is at least one, with `<base>` being `develop` under develop/main and `main` under trunk. Under `agents-md`: `grep -c '^## GitHub collaboration' AGENTS.md` prints 1, `grep -Eq '^## Agent instructions|^[[:space:]]*@(\./)?AGENTS\.md[[:space:]]*$' CLAUDE.md` succeeds, and `grep -q '^## GitHub collaboration' CLAUDE.md` fails. Under `claude-md`: `grep -c '^## GitHub collaboration' CLAUDE.md` prints 1 and `AGENTS.md`, if it exists, has no such section. Under `none`, SKIP with that reason. A second copy in the other file is a failure, not extra coverage — unless the user declined the move, in which case report the criterion as failed with that reason rather than passed.

`gh workflow list` is deliberately not a criterion. It reads the workflows on the remote default branch, and this skill writes files without committing or pushing them, so the check would fail on every honest run. Mention it as the user's follow-up after they push.

## 7. Done

Report what ran and what did not. Two things need saying explicitly.

Required status checks stay out of the first-run ruleset, and the reason is not that GitHub refuses them — it does not. Measured on a fresh repository: a ruleset update carrying `required_status_checks: [{"context": "test"}]` returned 200 while the repository had no workflow runs at all, and the same call accepted a context that no job will ever report. The result of that second case was a pull request reading `blocked`, with no error anywhere, because the rule was waiting for a check that never arrives. So require only a name you have watched report, and print the follow-up command once CI has gone green. It repeats the whole ruleset, because an update replaces the ruleset rather than merging into it:

```bash
id=$(gh api repos/{owner}/{repo}/rulesets --jq '.[] | select(.name=="protect-long-lived-branches") | .id')
gh api -X PUT "repos/{owner}/{repo}/rulesets/$id" --input - <<'JSON'
{ "name": "protect-long-lived-branches", "target": "branch", "enforcement": "active",
  "conditions": { "ref_name": { "include": ["refs/heads/main"], "exclude": [] } },
  "rules": [
    { "type": "deletion" }, { "type": "non_fast_forward" },
    { "type": "required_status_checks",
      "parameters": { "strict_required_status_checks_policy": false,
                      "required_status_checks": [ { "context": "test" }, { "context": "pr-title" } ] } },
    { "type": "pull_request",
      "parameters": { "required_approving_review_count": 0,
                      "dismiss_stale_reviews_on_push": false,
                      "require_code_owner_review": false,
                      "require_last_push_approval": false,
                      "required_review_thread_resolution": false } }
  ] }
JSON
```

The `context` values are check-run names, not workflow names and not always the YAML job id: GitHub reports a job's `name:` when it sets one and the id otherwise. `test` and `pr-title` are correct for the templates because those jobs set no `name:`; on a repository that does, read the names from a run that reported them — `gh api repos/{owner}/{repo}/commits/<sha>/check-runs --jq '.check_runs[].name'` — rather than translating the YAML ids. A renamed job silently un-requires nothing — the rule keeps pointing at a name that no longer reports. The second run, after CI has gone green once, detects the check names and adds them — and if you skip this split, the result is a branch that is permanently locked because its first required check can never pass, which is worse than no check at all.

Job names are a public contract once a ruleset requires them: renaming `pr-title` or `test` silently un-requires the check, and the branch starts accepting PRs that never ran it. Treat the names in the templates as fixed.

If the user wants the `to-tickets` ticket flow, they should run `/setup-matt-pocock-skills` first. This skill does not depend on it; saying so prevents a false ordering constraint.

Close with the human-only remainder: secrets are never filled in, only listed as "configure these in Settings"; branch names and ruleset contents are chosen here but the remote settings may need admin rights; and enforcement on a private Free plan has to be held by people and the local hook.

## Boundaries

The skill does not create a deployment pipeline. Any concrete pipeline binds the skill to one company's infrastructure, so it only grows a repository's gate, never its delivery path.

It does not probe plan names, and it does not install `gh`. Missing tooling is reported with the command to fix it.

It does not delete `develop`, or any branch. A quiet `develop` gets a sentence saying trunk may suit the repo better; removal stays a human decision.

It rewrites nothing that already works. A role covered by a workflow under another name is reported with the file that covers it, and only the missing roles are written; where a file covers half a role, the template is trimmed to the other half rather than duplicated. Coverage is read from behaviour — trigger, condition, command — with `workflow_roles` as the list of files to open, never as the answer.

It does not write `CODEOWNERS`, `dependabot.yml`, `ISSUE_TEMPLATE/`, `CONTRIBUTING.md`, or `CODE_OF_CONDUCT.md`, because none of them pay for themselves on a new repo. `CODEOWNERS` is offered once, as a suggestion, when contributors exceed one.

The agent rules it writes are not a contributor handbook. They sit where an agent already reads at session start and say what the agent must do; teaching a person to use git is a different document with a different reader, and writing it would put the skill's maintenance cost on prose that ages fastest.

## Reading mode: `--check`

With `--check`, do none of the above writing. Run `detect.sh`, read the state file, and print five headings in this order, a short paragraph each: branch model, workflow conflicts, what can be enforced, required checks, agent rules.

- **Branch model.** Compare the recorded choice with current evidence. A `develop` that went quiet, or one that now carries a deploy job, is the common drift.
- **Workflow conflicts.** Duplicate title checks, two workflows claiming the same job name, a role the recorded state counts as covered while `workflow_roles` no longer lists a file for it, and a `ci_trigger` that no longer matches the recorded `ci_tier` — a test job moved behind a `branches:` filter is the common drift.
- **Enforcement.** Whatever the ruleset probe returned, in the words step 2 prescribes: available, unavailable, or unmeasured.
- **Required checks.** Whether the recorded check names have actually run. The fact lives in the Actions history: `gh run list --workflow=ci.yml --status success --limit 1` returning a run, or `gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?status=success&per_page=1"` returning a non-empty array. With no remote, say unmeasured.
- **Agent rules.** Whether the rules section sits where the recorded `agent_rules` layout says, whether `CLAUDE.md` points at `AGENTS.md` under `agents-md`, and whether a second copy has appeared in the other file — that copy is the drift this check exists for. The title example in the rules is the other: a rules file still naming a type the title check now rejects sends every agent into a failing PR.

Diagnostics and repair stay separate commands on purpose — it leaves a moment for the user to say no.
