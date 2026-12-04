# skills

A collection of skills for AI coding agents: small, opinionated runbooks an agent can follow end to end. There is one so far, [`setup-github-collab`](skills/setup-github-collab/), which gives a Git repository a GitHub collaboration setup it can defend.

## Install

Pick one of the three paths. Running two of them installs the same skill twice, in two places, and you will get to debug which copy is stale.

_Unverified (未验证): the repository is not published yet, so none of the three paths has been run against it end to end. The syntax follows the Claude Code marketplace reference and the skills CLI reference; what has not been exercised is the published repository behind the commands._

### Claude Code, from the plugin marketplace

```bash
claude plugin marketplace add fansanqiu/skills
claude plugin install fansanqiu-skills@fansanqiu
```

If `marketplace add` refuses this repository, take the `npx` path instead — it reaches the same files without going through the marketplace registry.

### Any supported agent, from the skills CLI

```bash
npx skills@latest add fansanqiu/skills -a claude-code --skill setup-github-collab
```

Replace `claude-code` with `codex` or another agent name; `-a '*'` targets every agent the CLI detects. Add `-g` to install for every project rather than the current one. Requires Node 22.20 or later.

### Clone and symlink, for a copy you can edit

```bash
git clone https://github.com/fansanqiu/skills ~/src/skills
ln -s ~/src/skills/skills/setup-github-collab ~/.claude/skills/setup-github-collab
```

Claude Code loads `~/.claude/skills/*/SKILL.md` at session start, so edits in the clone take effect on the next session with no reinstall. Point the link at the skill directory, not at the repository root — the root holds the plugin manifest and the README, and a skill directory holds `SKILL.md`.

## What `setup-github-collab` does

It covers three things a repository needs to be worked on by more than one person (or by one person who intends to come back later), and it decides how much of them you need before writing any of them.

**Branch discipline.** The interesting part is not the files, it is the decision in front of them. A second long-lived branch (`develop`) pays for itself only when something downstream actually uses it: a deploy on `develop`, or a staging environment behind it. Without one, `develop` is a place where unverified code waits for a verifier who never comes — more branches, no more safety. So the skill reads the repository's workflows, environments, and ninety-day commit history, and picks trunk unless the evidence says otherwise. It reports the conclusion together with the evidence and the condition that would flip it, so a wrong call costs you one sentence to correct.

**PR shape.** A three-line pull request template and a title-format check. The title check earns its place even in a solo repository: with squash merges the PR title becomes the commit subject, so the title format is the commit history format. The template is deliberately short — "what changed" written by the author for the author carries no information. "How you verified it" is the one line worth preserving, because it is the only place a future reader can hold you to something.

**Merge automation.** Closing linked issues on merge, deleting merged head branches, tagging and creating a release when `main` moves. GitHub does the first two natively on trunk repositories, and the skill says so instead of adding workflows that duplicate them. Where a second branch exists, the state cannot be expressed as a repository setting — `delete_branch_on_merge` would delete `develop` along with every merged feature branch — so a workflow does it and keeps exactly the two long-lived names.

What holds across all three: the skill probes before it writes, shows a diff instead of overwriting an existing file, and never reports success without running its own checks. It needs `git` and an authenticated `gh`; without a GitHub remote it still writes the files and prints the `gh repo create` step. Remote setting changes are printed as paste-ready commands by default, because they affect every collaborator and are not something to perform silently inside a one-word "set me up".

### What it does not do

**Deployment pipelines.** No deploy job, no staging deploy, no package publishing. Anything that assumes a specific host makes the skill serve exactly one project. The branch model decision reads whether a deploy exists; it never creates one.

**Secrets.** It will not fill them in. It prints the list of names to configure under Settings.

**Governance files.** No `CODEOWNERS`, `dependabot.yml`, issue templates, or contribution guidelines are written by default. The one exception is a suggestion rather than a file: once a repository has more than one contributor, the skill proposes `CODEOWNERS` and leaves the decision with you.

**Functional retrofit.** If a repository already has a workflow that does the same job under a different file name, the skill does not detect it; it only checks whether its own file names exist. On such a repository it will report a conflict rather than silently produce a second, parallel check — but you are the one who decides which one to keep.

## 中文简介

`skills` 是给 AI coding agent 用的技能合集，目前只有 `setup-github-collab` 一个。它在任意 Git 仓库里初始化 GitHub 协作配置，先按仓库自身的证据判断该用 trunk 还是 develop/main，再只落这个选择撑得起来的那几个文件，覆盖三件事：分支纪律、PR 形状、合并自动化。它不做部署流水线，不代填 secrets，也不覆盖已有文件——判断结论会连同证据和推翻条件一起给出，验收判据不过就不报告成功。安装从上文三条路径里选一条即可。
