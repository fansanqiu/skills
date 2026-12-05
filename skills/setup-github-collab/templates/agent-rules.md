## GitHub collaboration

Rules for any agent working in this repository. The person asking may not use
git at all: they describe the change in plain words, the agent does every git
step below, and anything that needs a decision is explained back in plain
words in the language they used. The branch model, the CI tier and what is
deliberately left off are recorded in `docs/agents/github-collab.md`. Where
another file in this repository gives a different git instruction, follow this
section and mention the difference to the person.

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
   `git switch --no-track -c <type>/<short-slug> origin/__BASE__`. `--no-track`
   keeps the new branch from treating `__BASE__` as its upstream. One task,
   one branch. Never commit on `__BASE__` or `main` directly.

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
   `git merge-tree --write-tree --name-only origin/__BASE__ HEAD`. Exit code 0
   means no conflict. Exit code 1 means someone else changed the same lines in
   a change that has already merged; the files are listed between the first
   line and the first blank line. (`merge-tree --write-tree` needs git 2.38; on an older git, run
   `git merge --no-commit --no-ff origin/__BASE__`, read the result, then
   `git merge --abort`.) On a conflict:
   - Stop, and tell the person which files conflict and whose change it was —
     `git log --oneline origin/__BASE__ -- <file>` names it.
   - Show both versions of the conflicting lines — `git show HEAD:<file>` and
     `git show origin/__BASE__:<file>` — and offer three choices: keep theirs,
     keep ours, or combine them. Wait for the answer.
   - Apply it with `git merge origin/__BASE__` on the task branch, edit the
     files as chosen, and confirm `git diff --check` reports no leftover
     conflict markers. Then `git add <file>…`, rerun step 2, and
     `git commit --no-edit`. Merging the base in rather than rebasing keeps
     the push a normal one.
4. Push with `git push -u origin HEAD`, then open the pull request:
   `gh pr create --base __BASE__ --title "<type>: <summary>" --body-file <file>`,
   with the body written to that file first. Without `--title` and a body,
   `gh` stops to ask interactively.
5. If a check fails, read its log (`gh pr checks`, then
   `gh run view <run-id> --log-failed`), explain the failure in plain words,
   and propose a fix. Never weaken the check.

### After the merge

1. Confirm `gh pr view <number> --json state` says `MERGED`.
2. Run `git fetch origin --prune`, so the next steps see the merged base.
3. `git switch --detach origin/__BASE__`, then `git branch -D <branch>`. Use
   `-D`: after a squash merge the branch's own commits never reach the base,
   so `-d` refuses. The merged state from step 1 is the proof that nothing is
   lost.
4. If `git ls-remote --heads origin <branch>` prints anything, the remote
   branch survived the merge; run `git push origin --delete <branch>`.
5. If `git stash list` still holds what was set aside at the start, remind the
   person and ask whether to bring it back with `git stash pop`. Never drop it.

### When a merged change broke something

Undo it with a new change, never by rewriting history:

1. Find the merged commit: `git log --oneline origin/__BASE__`. The subject
   carries the pull request number.
2. `git switch --no-track -c revert/<number> origin/__BASE__`, then
   `git revert --no-edit <sha>` (a merge commit needs
   `git revert --no-edit -m 1 <sha>`).
3. Open a pull request like any other, titled `fix: revert #<number> <what it
   undoes>` — git's own `Revert "…"` subject does not pass the title check. The
   broken change stays in the history, so reverting the revert restores it.

Never `git reset --hard`, and never force-push.

### Pull request shape

- Titles look like `feat: <summary>`. Merges are squash merges, so the title
  becomes the commit subject; write it for someone reading `git log`.
- The body follows `.github/pull_request_template.md`. When the change
  resolves an issue, link it on its own line as `Closes #<n>`.
