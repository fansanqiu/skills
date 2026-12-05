## GitHub collaboration

Rules for any agent working in this repository. The person asking may not use
git at all: they describe the change in plain words, the agent does every git
step below, and anything that needs a decision is explained back in plain
words in the language they used. The branch model, the CI tier and what is
deliberately left off are recorded in `docs/agents/github-collab.md`.

### Before changing anything

1. If `git config core.hooksPath` prints nothing, run
   `git config core.hooksPath .githooks`. A fresh clone has no push guard
   until this runs.
2. Run `git fetch origin --prune`. The local copy of `__BASE__` is not trusted:
   without a fetch it cannot even show that it is behind.
3. If this is a new task and `git status --porcelain` lists changes, they belong
   to something else. Tell the person which files, then
   `git stash push -u -m "<what they look like>"` — never discard them — and
   say that `git stash pop` brings them back.
4. Start the branch from the remote base, not from whatever is checked out:
   `git switch -c <type>/<short-slug> origin/__BASE__`. One task, one branch.
   Never commit on `__BASE__` or `main` directly.

### While working

- Stay inside what was asked. If the change grows, stop and ask.
- Do not edit `.github/workflows/`, `.githooks/` or repository settings to make
  a check pass.

### Before opening or updating the pull request

1. Stage only the files this task changed, by name: `git add <path>…`. Never
   `git add -A` or `git add .`.
2. Run the lint and test commands the CI workflow runs, when they can run on
   this machine. When they cannot, say so in the pull request.
3. Check for conflicts before pushing: `git fetch origin`, then
   `git merge-tree --write-tree origin/__BASE__ HEAD` (git 2.38 or later). Exit
   code 0 means no conflict. Anything else means someone else changed the same
   lines in a change that has already merged:
   - Stop, and tell the person which files conflict and whose change it was —
     `git log --oneline origin/__BASE__ -- <file>` names it.
   - Show both versions of the conflicting lines and offer three choices: keep
     theirs, keep ours, or combine them. Wait for the answer.
   - Apply it with `git merge origin/__BASE__` on the task branch, resolve the
     files as chosen, rerun step 2, and commit. Merging the base in rather than
     rebasing keeps the push a normal one.
4. Push with `git push -u origin HEAD`, then open the pull request against
   `__BASE__`.
5. If a check fails, read its log (`gh pr checks`, then
   `gh run view <run-id> --log-failed`), explain the failure in plain words,
   and propose a fix. Never weaken the check.

### After the merge

1. Confirm `gh pr view <number> --json state` says `MERGED`.
2. `git switch --detach origin/__BASE__`, then `git branch -D <branch>`. Use
   `-D`: after a squash merge the branch's own commits never reach the base,
   so `-d` refuses once the remote branch is gone. The merged state from
   step 1 is the proof that nothing is lost.
3. If `git ls-remote --heads origin <branch>` still lists the branch, run
   `git push origin --delete <branch>`.

### When a merged change broke something

Undo it with a new change, never by rewriting history:

1. Find the merged commit: `git log --oneline origin/__BASE__`. The subject
   carries the pull request number.
2. `git switch -c revert/<number> origin/__BASE__`, then `git revert <sha>`
   (a merge commit needs `git revert -m 1 <sha>`).
3. Open a pull request like any other. The broken change stays in the history,
   so reverting the revert restores it.

Never `git reset --hard`, and never force-push.

### Pull request shape

- Titles look like `feat: <summary>`. Merges are squash merges, so the title
  becomes the commit subject; write it for someone reading `git log`.
- The body follows `.github/pull_request_template.md`. When the change
  resolves an issue, link it on its own line as `Closes #<n>`.
