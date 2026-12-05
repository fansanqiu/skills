## GitHub collaboration

Rules for any agent working in this repository. The branch model, the CI tier
and what is deliberately left off are recorded in `docs/agents/github-collab.md`;
read that file before changing branches, CI or merge settings.

- One change, one short-lived branch. Create it from `main`, name it
  `<type>/<short-slug>`, and delete it after the pull request merges. Never
  commit or push to `main` directly.
- Open a pull request for every change, and merge it only after every check is
  green. If a check fails, a rebase conflicts, or the change grows beyond what
  was asked, stop and report — do not force a green by weakening the check.
- Do not edit `.github/workflows/` or repository settings to make a failing
  check pass.
- Never force-push a branch that has an open pull request.
- Pull request titles look like `feat: <summary>`. Merges are squash merges, so
  the title becomes the commit subject; write it for someone reading `git log`.
- The pull request body follows `.github/pull_request_template.md`. When the
  change resolves an issue, link it on its own line as `Closes #<n>`.
- Someone who does not work in git asks for the change in plain language. The
  agent makes the branch, the commit and the pull request, and reports the PR
  link back.
