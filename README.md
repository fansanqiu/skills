# skills

Agent skills as short, opinionated runbooks. One so far: [`setup-github-collab`](skills/setup-github-collab/), which gives a repository a GitHub collaboration setup it can defend.

## Install

Pick one path. Running both installs the skill twice and you get to debug which copy is stale.

```bash
npx skills@latest add fansanqiu/skills -a claude-code --skill setup-github-collab
```

Replace `claude-code` with `codex` or another agent; `-a '*'` targets every agent the CLI detects; `-g` installs for every project. Requires Node 22.20 or later.

For a copy you can edit, clone and symlink:

```bash
git clone https://github.com/fansanqiu/skills ~/src/skills
ln -s ~/src/skills/skills/setup-github-collab ~/.claude/skills/setup-github-collab
```

Claude Code reads `~/.claude/skills/*/SKILL.md` at session start, so edits take effect next session. Point the link at the skill directory, not the repository root.

## setup-github-collab

Five roles: CI, PR title, branch source, merge automation, agent rules. The skill decides which ones a repository needs, then fills only the missing ones — existing workflows are classified by what they do, not by filename, so a repository that already covers a role is not asked to duplicate it.

**Agent rules.** A step-by-step procedure for the agent working on someone's behalf, so a person who does not use git can describe a change and get a reviewed PR: install the push guard, fetch, set aside unrelated edits, branch from the remote base, stage only the task's files, check for conflicts before pushing and explain them in plain words, clean up after merge, and undo a bad merge with `git revert`, never `reset`. You pick where they live: `AGENTS.md` with a pointer in `CLAUDE.md` (recommended, so every agent reads one copy), `CLAUDE.md` alone, or nowhere. Either way the rules exist in one file only.

**Branch model.** A second long-lived branch pays for itself only when something downstream uses it: a deploy on `develop`, or a staging environment behind it. Without one, `develop` is where unverified code waits for a verifier who never comes. The skill reads workflows, environments and 90-day history, picks trunk by default, and reports the conclusion with the evidence and the condition that would flip it.

**PR shape.** A four-line template and a title-format check. With squash merges the title becomes the commit subject, so the format is the history format.

**Merge automation.** Closing linked issues, deleting merged branches, tagging a release. GitHub does the first two natively on trunk, and the skill says so instead of duplicating them.

It probes before writing, never overwrites an existing file, and does not report success without running its own checks. It needs `git` and an authenticated `gh`; remote setting changes are printed as paste-ready commands by default.

### Not in scope

Deployment pipelines, secrets, and governance files (`CODEOWNERS`, `dependabot.yml`, issue templates). Details and boundaries: [SKILL.md](skills/setup-github-collab/SKILL.md).

## 中文简介

`skills` 是给 AI coding agent 用的技能合集，目前只有 `setup-github-collab`：按仓库自身证据判断该用 trunk 还是 develop/main，再补齐 CI、PR 标题检查、分支来源检查、合并自动化、agent 协作规则这五类角色，已有的等价流程按行为识别并跳过。agent 规则放在哪由用户选：AGENTS.md 加 CLAUDE.md 指针（推荐）、只用 CLAUDE.md，或不写；无论哪种，规则只有一份。不写部署流水线，不代填 secrets，不覆盖已有文件，验收不过不报告成功。
