---
name: setup-github-collab
description: Set up a repo's GitHub collaboration layer — CI, PR checks, PR template, local push guard, and branch rules — choosing trunk or develop/main from the repo's own evidence, for new repos or repos with no PR checks and no agreed branch model.
disable-model-invocation: true
---

# Setup GitHub Collaboration

This is a prompt-driven skill, not a deterministic script. `detect.sh` gathers facts; the judgements below are made by reading those facts, showing the evidence, and asking only where evidence cannot decide. It does not depend on `setup-matt-pocock-skills`: run it standalone. If that skill is installed later, the two write different files and do not collide.

The premise worth stating up front: a second long-lived branch is not a best practice. It is the price of a staging environment or a release gate. Without either, `develop` becomes a place where unverified code sits and nobody verifies it, so branch count rises and safety does not. That asymmetry — trunk chosen wrongly is visible and reversible, develop chosen wrongly is invisible and usually harmless — is why the default here is trunk and `develop` must be earned from evidence.

## 1. Explore

Run `detect.sh` from this skill's directory. It reads only and writes nothing. It returns one JSON object covering: `gh` (installed, authenticated, host), `repo` (is git, slug, exists, visibility, default branch, admin, contributor count), `branch_model` (suggested plus a list of evidence strings), `capabilities` (whether rulesets are enforceable, and why), `existing` (branches, workflow filenames, ruleset names, PR template, CODEOWNERS, `core.hooksPath`), and `stack` (kind, evidence files, release marker).

Then read `docs/agents/github-collab.md` if it exists. That file is this skill's memory from a previous run: prose for a human plus a fenced block for the machine. When present, treat every answered question as settled — do not re-ask the branch model or the CI tier — and reduce step 2 to a diff between the recorded decisions and current facts.

The fenced block carries decisions only, under fixed keys — [templates/github-collab.md](templates/github-collab.md) is the skeleton, so write those keys and no others. It deliberately does not record capabilities. A plan can be upgraded, a private repo can go public, someone can switch a ruleset off in the UI — a stored capability goes stale, and stale data is more dangerous than none because the next run trusts it instead of looking. Recompute facts on every run; persist only what a human chose.

The path is `docs/agents/` rather than the repo root because agents already look there for their configuration, next to the domain, issue-tracker, and triage-label files another skill writes.

Open the files `detect.sh` reported. A workflow named `ci.yml` may already run tests under a different shape; you are checking what exists, not guessing from names.

Stop here and report if any of these is true: `gh` is not installed (give the install command), `gh` is not authenticated (give `gh auth login`), or this is not a git repository (explain `git init` and `gh repo create`). Write no files in those cases. If the repo is local but has no GitHub remote, continue — files can still be written — but plan to skip every remote write and print the commands instead.

## 2. Report

State the branch-model verdict first, then a capability report, then the gap list. A verdict is not a word; it is a sentence someone can argue with, so it carries three parts: the conclusion, the evidence quoted as it came back, and the condition under which you would switch. Here is the shape, using a real case:

> Recommend trunk. `gh api repos/{owner}/{repo}/branches/develop` returned `404 Not Found`; no file under `.github/workflows/` contains both a `branches: [develop]` trigger and a deploy step; `commits?sha=main&since=<90 days ago>` shows a single distinct author. If you actually need an integrated-but-unreleased branch, say so and I will switch to develop/main — that adds `on-merge.yml` and `docs/agents/git-workflow.md`.

Quote the evidence literally. "No deployment on develop" is a conclusion; `404 Not Found` and the absence of a `branches: [develop]` line are evidence. A verdict missing any of the three parts forces the user either to accept blind or to reject blind.

The evidence hierarchy decides how much you speak. A workflow that deploys on push to `develop`, or an `environment` that `develop` triggers, is strong evidence for develop: decide, show the evidence, do not ask. A `develop` branch with commits in the last 90 days and at least two authors is a recommendation: offer it once, in one question. A `develop` branch with no commits in 90 days means trunk, and you say plainly that the branch looks abandoned — but deleting it is the user's call and never yours. No `develop` at all means trunk. A `develop` that exists but whose activity could not be measured — there is no remote to ask — is not the abandoned case: say the branch is present and its activity is unmeasured, and ask, because a repository that keeps one locally usually has a reason. One rule outranks all of these: if the user states the branch model directly, take it. Say in one line what their choice buys or costs, then proceed — the verdict exists to save them a decision, never to overrule one they have already made.

The capability report is short and factual: whether rulesets are enforceable, based solely on `GET /repos/{owner}/{repo}/rulesets` returning 200 or 403, stated as in `Enforcement: available — GET /repos/{owner}/{repo}/rulesets returned 200`. A 200 there means the repository's plan allows rulesets; it does not mean this account can set one, because a public repository answers that endpoint for anyone who can read it. Pair the two: at `admin: false`, say `Enforcement: available on this repository — not from this account`, and expect the printed commands to come back 403. When the endpoint was never called, write `Enforcement: unmeasured — no remote to ask` and stop there: unmeasured is not the same claim as unavailable, and the next step differs. Do not infer the plan. That endpoint's answer covers branch protection and required status checks too, because the plan threshold for all three is identical, whereas `.plan.name` is an object whose values GitHub never enumerates and which reads as legacy strings like `"Medium"`. For everything else — environment reviewers, auto-merge — do not predict. Try the call at write time and report what came back.

When the capability report says enforcement is unavailable, say what that changes: the files are still complete, but merges are held by discipline and the local hook only. A user who believes a gate exists but does not is worse off than one who knows there is none.

End the report with the gap list: files that would be created, and files that already exist and would be left alone or shown as a diff.

## 3. Ask

Ask only what `detect.sh` cannot prove and the state file does not already record:

- **CI tier.** Whether CI can run is a fact; whether it is worth running is a trade-off. Lay out the cost when you ask: standard runners on a public repo are free; a private repo includes $12/month on Free and $18/month on Pro/Team; macOS minutes cost about ten times Linux. Then let them choose the tier, or skip CI — and recommend the first, which is what the template ships. Release-PRs-only is a second tier that exists only under develop/main; a single-branch repo has no release PRs, so do not offer it there.
- **Stack preset** when `detect.sh` is ambiguous between a Node project and an iOS project, or sees neither.
- **`require-linked-issue`**, offered off by default with one line of reasoning, and only raised if issues are plausibly an external input surface.
- **Permission to execute remote writes**, which defaults to no (step 5).

Do not ask what the evidence already answers. Do not ask the branch model when strong evidence settled it, and never re-ask anything the state file records. Do not ask about visibility, default branch, package manager, contributor count, or which workflows exist — those are facts you can read. Do not ask whether you may overwrite a file: the answer is always no.

## 4. Draft

List every file you intend to write, each with the template it comes from, and mark which set it belongs to.

Baseline, written under either branch model: `.github/workflows/ci.yml` from [templates/ci-node.yml](templates/ci-node.yml) or [templates/ci-ios.yml](templates/ci-ios.yml); `.github/workflows/pr-title.yml` from [templates/pr-title.yml](templates/pr-title.yml); `.github/pull_request_template.md` from [templates/pull_request_template.md](templates/pull_request_template.md); `.githooks/pre-push` from [templates/pre-push.sh](templates/pre-push.sh), a hook that reads the refs being pushed and refuses a direct push to a long-lived branch.

Develop/main adds three: `.github/workflows/pr-policy.yml` from [templates/pr-policy.yml](templates/pr-policy.yml); `.github/workflows/on-merge.yml` from [templates/on-merge.yml](templates/on-merge.yml); `docs/agents/git-workflow.md` from [templates/git-workflow.md](templates/git-workflow.md).

The relationship between the title check and the policy check matters: `pr-policy.yml` replaces `pr-title.yml` rather than sitting beside it. It performs the title check and adds the branch-source jobs, so writing both would check titles twice. Write `pr-title.yml` only under trunk, `pr-policy.yml` only under develop/main. Its three branch jobs — `main-only-from-develop`, `develop-not-from-main`, `require-linked-issue` — compare branch-name strings and are therefore nominal checks, not a security boundary; say that when you present them.

The PR template is four lines on purpose: an optional closing reference, a one-sentence summary, how it was verified, and known limitations. The `Closes #` line is a prompt to delete when there is no issue — it sits there because a closing reference has to occupy a line of its own to count as one, not because every PR has one. The usual four-section template is ceremony on a one-person project — "what changed" written for yourself carries no information you did not already have. The verification line stays because it is the only place that will later contradict you.

`on-merge.yml` is three jobs doing what GitHub does natively once you have a second long-lived branch: close issues when `develop` is merged, delete the merged head branch while sparing `develop` and `main`, and tag plus release when `main` is merged. Every one of these is free in trunk, which is the real reason they only appear here. The deletion job exists because `delete_branch_on_merge` cannot express "except these two names".

For any target file that already exists, show a diff or a "would be left as is" line. Never overwrite. An existing `ci.yml` that runs something other than lint and test is a conflict rather than a pass: say what it does and offer the template's job beside it, because criterion 1 otherwise goes green on a file that gates nothing. The same applies to `docs/agents/git-workflow.md` when a hand-written version is already there.

## 5. Write

Substitute the four placeholders, and only these four, all defined inside `templates/`:

| Placeholder | Meaning |
|---|---|
| `__PROJECT__` | Xcode project name, without the `.xcodeproj` suffix |
| `__SCHEME__` | Xcode scheme name |
| `__PKG_MANAGER__` | `pnpm`, `npm`, or `yarn` |
| `__BRANCHES__` | protected long-lived branch refs, space-separated: `refs/heads/main`, plus `refs/heads/develop` under develop/main |

Repository identity is never a placeholder: use `${{ github.repository }}` and `${{ github.repository_owner }}` inside workflows and never a literal `owner/repo`. After writing, grep the output for the tokens above and confirm zero hits; a leftover token is a broken workflow, not cosmetic noise.

Remote writes are printed, not performed, unless the user explicitly authorized them in step 3. That default exists because `gh api` PATCH and POST calls change settings for every collaborator and are not visibly reversible inside a "set up my repo" request. Print the commands so they can be pasted, with `{owner}/{repo}` resolved from `detect.sh`'s `repo.slug`. `${{ github.repository }}` is an Actions expression and a shell pastes it literally, so it belongs inside a workflow file and nowhere else. When `repo.slug` is null there is nothing to resolve — leave the literal `{owner}/{repo}` in the command and say that `gh repo create` comes first. Inventing an owner is worse than a token the user is told to fill.

One write is local and safe to perform without asking: setting `core.hooksPath` to `.githooks` so the pre-push guard actually runs. It is per-clone and reversible with one command, and without it the hook file is inert — a guard nobody installed. Run `chmod +x .githooks/pre-push` in the same breath: a hook without the executable bit is just as inert, and the failure is silent. In a repo that already points `core.hooksPath` somewhere else, do not repoint it; report the collision and let the user merge the hook into their existing directory.

The three settings and their reasons: squash-only merges, so a PR title becomes the commit subject and `pr-title.yml` is formatting the history rather than decorating the PR list; `delete_branch_on_merge` set true under trunk and left false under develop/main, because the setting also deletes the head branch and `develop` is a head branch when it merges to `main`; a ruleset protecting the long-lived branches with `required_approving_review_count: 0`, so a solo maintainer still needs a PR but not a second person. That payload is the one artifact with no template behind it, so print it in full rather than describing it:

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

If `detect.sh` reports `admin: false`, write the files anyway and skip every remote write; treat `admin: null`, which means it was never probed, the same way. Reporting "not permitted" and "not configured" as one failure makes a complete local result look like a broken setup.

Then write `docs/agents/github-collab.md`: prose describing the chosen model, the items deliberately left off and why, and the fact that a rerun only fills gaps, followed by the fenced block described in step 1. On a rerun, update the decisions that changed and leave the rest of the prose alone; regenerating the file from scratch would erase whatever the maintainer added.

When a remote write runs and fails, report the status code and the response body verbatim. `403` with a plan message and `422` with a validation message are different problems, and paraphrasing them into "permission denied" throws away the only part that identifies the fix.

## 6. Verify

All seven must pass before you report success. A criterion that ran and failed is a failure, not a caveat. A criterion that could not run is SKIP with the reason stated — no remote, or a branch model the criterion does not apply to — never passed, and never counted as a failure. What is not allowed is marking a criterion passed that was not run.

1. The four baseline items exist: `ci.yml` (from the template, or reported as an existing conflict per step 4), `pr-title.yml` or `pr-policy.yml`, `pull_request_template.md`, `.githooks/pre-push`.
2. Every written YAML file parses, and `sh -n .githooks/pre-push` passes. Use whatever parser the machine has — `ruby -ryaml`, `python3` with PyYAML, or `yq` — and name the one you used; a parse error is a failure whichever tool reports it.
3. No placeholder token remains in any written file.
4. `docs/agents/github-collab.md` exists and its fenced block parses.
5. If `core.hooksPath` was set, `git config core.hooksPath` prints `.githooks`.
6. Under develop/main, both `on-merge.yml` and `docs/agents/git-workflow.md` exist.
7. If a ruleset was created, `GET /repos/{owner}/{repo}/rulesets` lists its name.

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

The `context` values are job names, not workflow names: `test` from `ci.yml`, `pr-title` from `pr-title.yml`, and under develop/main the same title job lives inside `pr-policy.yml`. A renamed job silently un-requires nothing — the rule keeps pointing at a name that no longer reports. The second run, after CI has gone green once, detects the check names and adds them — and if you skip this split, the result is a branch that is permanently locked because its first required check can never pass, which is worse than no check at all.

Job names are a public contract once a ruleset requires them: renaming `pr-title` or `test` silently un-requires the check, and the branch starts accepting PRs that never ran it. Treat the names in the templates as fixed.

If the user wants the `to-tickets` ticket flow, they should run `/setup-matt-pocock-skills` first. This skill does not depend on it; saying so prevents a false ordering constraint.

Close with the human-only remainder: secrets are never filled in, only listed as "configure these in Settings"; branch names and ruleset contents are chosen here but the remote settings may need admin rights; and enforcement on a private Free plan has to be held by people and the local hook.

## Boundaries

The skill does not create a deployment pipeline. Any concrete pipeline binds the skill to one company's infrastructure, so it only grows a repository's gate, never its delivery path.

It does not probe plan names, and it does not install `gh`. Missing tooling is reported with the command to fix it.

It does not delete `develop`, or any branch. A quiet `develop` gets a sentence saying trunk may suit the repo better; removal stays a human decision.

It does not retrofit by function. Missing files are added; an existing `pr-branch-check.yml` and `pr-develop-check.yml` that already do what `pr-policy.yml` would do are reported as a conflict rather than duplicated. Matching by filename is the limit of the first version, and saying so is cheaper than a repo with two overlapping checks.

It does not write `CODEOWNERS`, `dependabot.yml`, `ISSUE_TEMPLATE/`, `CONTRIBUTING.md`, or `CODE_OF_CONDUCT.md`, because none of them pay for themselves on a new repo. `CODEOWNERS` is offered once, as a suggestion, when contributors exceed one.

## Reading mode: `--check`

With `--check`, do none of the above writing. Run `detect.sh`, read the state file, and print four headings in this order, a short paragraph each: branch model, workflow conflicts, what can be enforced, required checks.

- **Branch model.** Compare the recorded choice with current evidence. A `develop` that went quiet, or one that now carries a deploy job, is the common drift.
- **Workflow conflicts.** Duplicate title checks, two workflows claiming the same job name, a `ci.yml` that runs nothing while the recorded tier says it does.
- **Enforcement.** Whatever the ruleset probe returned, in the words step 2 prescribes: available, unavailable, or unmeasured.
- **Required checks.** Whether the recorded check names have actually run. The fact lives in the Actions history: `gh run list --workflow=ci.yml --status success --limit 1` returning a run, or `gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?status=success&per_page=1"` returning a non-empty array. With no remote, say unmeasured.

Diagnostics and repair stay separate commands on purpose — it leaves a moment for the user to say no.
