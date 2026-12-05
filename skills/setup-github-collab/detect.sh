#!/usr/bin/env bash
#
# detect.sh — read-only probe for the setup-github-collab skill.
#
# This script exists to separate facts from opinions before the skill proposes
# anything. A branch model and a CI tier are decisions; whether `develop` has
# commits, whether the token can read rulesets, and which files already exist
# are facts. Facts are recomputed on every run from their source of truth. The
# decision the human made is what gets stored, never a capability snapshot,
# because a plan can be upgraded, a private repository can go public, and
# someone can switch a ruleset off in the UI — a stored capability outlives
# the condition that produced it and the next run would trust it.
#
# The output contract is one JSON object on stdout and nothing else, so the
# caller never has to parse prose. Diagnostics go to stderr: they are for a
# human who happens to be watching, not for the caller.
#
# Deliberate constraints, each with a reason:
#
#   * bash 3.2. That is what macOS ships and what this script will most often
#     meet. No associative arrays, no ${var^^}, no mapfile, no `declare -A`.
#   * No jq binary. gh carries its own jq engine behind --jq, which is enough
#     to shape every response asked for here. Requiring a separate jq would add
#     an install step to the one script whose job is to say whether the setup
#     can proceed at all.
#   * No writes, no non-GET requests. This runs before the user has agreed to
#     anything. A probe that mutates state turns "let me look" into a
#     commitment.
#   * Fields that could not be measured are null, not a plausible default.
#     A wrong fact is worse than a missing one, because the caller acts on it.
#
# Exit codes are a contract: 3 = gh not installed, 4 = gh not signed in,
# 2 = not a git repository, 0 = everything else. "Remote repository does not
# exist" and "no admin rights" return 0 on purpose: they are findings the
# skill can work around by writing local files and skipping the remote half,
# not failures that should stop the run. The JSON is still printed on the
# early-exit paths so the caller can report why it stopped without parsing
# stderr.

set +e
LC_ALL=C
export LC_ALL

DIAG() { printf 'detect.sh: %s\n' "$*" >&2; }

# --- JSON emitters ----------------------------------------------------------
#
# Everything below is quoted by hand because there is no jq binary. The inputs
# are branch names, file names, author identities and URLs. Git refs cannot
# contain control characters or spaces, and JSON only requires escaping the
# backslash, the double quote and the C0 controls; newlines, CR and tab are
# the only ones that can realistically reach an author name or email, so those
# are the ones handled explicitly.

json_str() {
  local s=$1
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '"%s"' "$s"
}

json_str_or_null() {
  if [ -n "$1" ]; then json_str "$1"; else printf 'null'; fi
}

json_num_or_null() {
  case $1 in
    ''|*[!0-9]*) printf 'null' ;;
    *) printf '%s' "$1" ;;
  esac
}

json_bool() {
  if [ "$1" = "true" ]; then printf 'true'; else printf 'false'; fi
}

# Reads newline-separated values on stdin and prints a JSON array. Blank lines
# are dropped: every caller passes the raw output of a command, and an empty
# command substitution is one blank line rather than zero lines.
json_array_from_lines() {
  local line first=1 out=''
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ "$first" -eq 1 ]; then
      out=$(json_str "$line")
      first=0
    else
      out="$out, $(json_str "$line")"
    fi
  done
  printf '[%s]' "$out"
}

# --- Environment checks -----------------------------------------------------
#
# The order of the three hard stops follows the order in the design's failure
# table: gh missing, then gh unauthenticated, then not a git repository. The
# order matters only when two are true at once; installing gh is the step
# every other fix depends on, so it is reported first. All three are computed
# regardless, because a JSON report with local facts is still useful on an
# early exit.

gh_installed=false
if command -v gh >/dev/null 2>&1; then
  gh_installed=true
fi

gh_authed=false
gh_host=${GH_HOST:-github.com}
gh_hosts=''
if [ "$gh_installed" = true ]; then
  # "Authenticated" here means a credential is configured for some host. It is
  # deliberately not the exit code of plain `gh auth status`: that command
  # verifies the token against the API, so a network blip exits non-zero and
  # would send the user to `gh auth login` when the credential is fine. The
  # JSON form exits zero and lists configured hosts even when a token is
  # rejected; a rejected token then shows up where it belongs, as a failed
  # probe with its HTTP status in can_enforce_why, not as "not logged in".
  hosts_out=$(gh auth status --json hosts --jq '.hosts | keys[]' 2>/dev/null)
  if [ $? -eq 0 ]; then
    if [ -n "$hosts_out" ]; then
      gh_authed=true
      gh_hosts=$hosts_out
    fi
  else
    # Fallback for a gh old enough not to know --json on this command. That
    # version does not verify the token, so its exit code is safe to trust.
    auth_status=$(gh auth status 2>&1)
    if [ $? -eq 0 ]; then
      gh_authed=true
    fi
    gh_hosts=$(printf '%s\n' "$auth_status" | awk '/^[A-Za-z0-9][A-Za-z0-9._-]*$/ {print}')
  fi
  first_host=$(printf '%s\n' "$gh_hosts" | sed -n '1p')
  if [ -n "$first_host" ]; then
    gh_host=$first_host
  fi
fi

is_git=false
repo_root=''
if git rev-parse --git-dir >/dev/null 2>&1; then
  is_git=true
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null)
  if [ -z "$repo_root" ]; then
    # A bare repository has no work tree; the git directory is the closest
    # thing to a root and keeps the path-based probes from scanning the cwd.
    repo_root=$(git rev-parse --git-dir 2>/dev/null)
  fi
fi
if [ -z "$repo_root" ]; then
  repo_root=$(pwd -P)
fi

# --- Local facts ------------------------------------------------------------
#
# These are read before the remote is touched because they answer questions
# the remote cannot: which stack the repository holds, which workflow files
# exist on disk right now (the remote list lags behind an unpushed branch),
# and whether a PR template or CODEOWNERS file is already there.

workflows_raw=''
workflows_dir="$repo_root/.github/workflows"
if [ -d "$workflows_dir" ]; then
  workflows_raw=$(find "$workflows_dir" -maxdepth 1 -type f \
    \( -name '*.yml' -o -name '*.yaml' \) -print 2>/dev/null \
    | sed 's#.*/##' | sort -u)
fi

# What each workflow does, as opposed to what it is called. The retrofit
# decision turns on this: a repository that already validates PR titles inside
# a file named `branch-policy.yml` has the behaviour, and reporting it as
# missing would ask for a second copy under our name. Each rule is narrow on
# purpose — a false positive claims work is done when it is not, which is worse
# than the conflict it would have replaced.
title_checks=''
branch_checks=''
test_workflows=''
merge_automation=''
merge_jobs=''
ci_trigger=''
if [ -d "$workflows_dir" ]; then
  for wf in "$workflows_dir"/*.yml "$workflows_dir"/*.yaml; do
    [ -f "$wf" ] || continue
    wname=$(basename "$wf")
    body=$(cat "$wf" 2>/dev/null)

    # Merge-time automation is decided first and then excluded from the two PR
    # gate roles. A workflow that reacts to `merged` compares branch names too —
    # it has to, to know which merge it is looking at — but it runs after the
    # gate has already passed, so counting it as the gate would let a repository
    # with no PR check at all read as covered.
    is_merge=false
    if printf '%s\n' "$body" | grep -Eq 'pull_request\.merged|merged[[:space:]]*==[[:space:]]*true'; then
      is_merge=true
      merge_automation="$merge_automation $wname"

      # Merge automation is three separate jobs, not one file. A repository can
      # delete the merged branch and still never close an issue, or tag a release
      # and leave the branch behind, so coverage is counted job by job.
      if printf '%s\n' "$body" | grep -Eq 'gh issue close'; then
        merge_jobs="$merge_jobs close-issues"
      fi
      if printf '%s\n' "$body" | grep -Eq 'gh api -X DELETE[^|]*(git/refs/heads|/git/refs)|git push[^|]*--delete'; then
        merge_jobs="$merge_jobs delete-head-branch"
      fi
      if printf '%s\n' "$body" | grep -Eq 'gh release create'; then
        merge_jobs="$merge_jobs create-release"
      fi
    fi

    if [ "$is_merge" = false ]; then
      # Title format: the PR title reaches a script, a conventional-commit
      # vocabulary is applied to it, and the file re-runs when the title is
      # edited. The last part is what separates a check from a workflow that
      # merely formats a title it was given at merge time.
      if printf '%s\n' "$body" | grep -Eq 'pull_request\.title|PR_TITLE' \
         && printf '%s\n' "$body" | grep -Eq '(feat|fix|chore)' \
         && printf '%s\n' "$body" | grep -Eq 'types:.*edited'; then
        title_checks="$title_checks $wname"
      fi

      # Branch provenance: one line compares the head ref against a long-lived
      # branch name. One-sided checks are the common shape — the trigger narrows
      # the base, so the script only has to look at the head — and demanding
      # both refs would miss them. The comparison has to be on one line, because
      # a job `if:` that merely mentions the branch is a trigger condition, not
      # a check. Inside a title check, a line that also names the base ref is
      # skipped: that is the release rule choosing a title pattern, not a
      # provenance gate. Only that line is skipped, not the file, because one
      # file can carry both a title job and the branch jobs.
      head_cmp='(head_ref|HEAD_REF|head\.ref)[^|]*(!=|==|=)[^|]*(main|develop)|(main|develop)[^|]*(!=|==|=)[^|]*(head_ref|HEAD_REF|head\.ref)'
      case " $title_checks " in
        *" $wname "*) cmp_lines=$(printf '%s\n' "$body" | grep -E "$head_cmp" | grep -Ev 'base_ref|BASE_REF|base\.ref') ;;
        *) cmp_lines=$(printf '%s\n' "$body" | grep -E "$head_cmp") ;;
      esac
      if [ -n "$cmp_lines" ]; then
        branch_checks="$branch_checks $wname"
      fi
    fi

    # Tests: a command that runs a suite or a linter. Where it runs matters as
    # much as whether it runs — a suite that only fires on PRs into main gates
    # exactly one kind of PR, and calling that "CI is set up" would let every
    # feature branch merge unchecked.
    if printf '%s\n' "$body" | grep -Eq '(npm|pnpm|yarn)[[:space:]]+(run[[:space:]]+)?(test|check|lint)|pytest|go test|cargo test|swift test|xcodebuild.*test'; then
      test_workflows="$test_workflows $wname"

      if printf '%s\n' "$body" | grep -Eq '^on:.*pull_request|^[[:space:]]*pull_request:'; then
        branches_line=$(printf '%s\n' "$body" \
          | awk '/^[[:space:]]*pull_request:/{f=1;next} f&&/^  [A-Za-z_]+:/{f=0} f' \
          | grep 'branches:')
        # A branches list naming both long-lived branches is not a release
        # filter: in a develop/main repository every PR targets one of them, so
        # the workflow runs on all of them and the tier is every-pr.
        if [ -z "$branches_line" ]; then
          this_trigger='every-pr'
        elif printf '%s' "$branches_line" | grep -q 'main' \
          && printf '%s' "$branches_line" | grep -q 'develop'; then
          this_trigger='every-pr'
        else
          this_trigger='release-prs-only'
        fi
      else
        this_trigger='push-only'
      fi

      # Keep the widest trigger seen: one workflow that runs on every PR makes
      # the repository's tier every-pr regardless of the others.
      if [ "$this_trigger" = 'every-pr' ]; then
        ci_trigger='every-pr'
      elif [ -z "$ci_trigger" ] || { [ "$ci_trigger" = 'push-only' ] && [ "$this_trigger" = 'release-prs-only' ]; }; then
        ci_trigger=$this_trigger
      fi
    fi
  done
fi

pr_template=false
for candidate in \
  ".github/pull_request_template.md" \
  ".github/PULL_REQUEST_TEMPLATE.md" \
  "pull_request_template.md" \
  "PULL_REQUEST_TEMPLATE.md" \
  "docs/pull_request_template.md" \
  "docs/PULL_REQUEST_TEMPLATE.md"; do
  if [ -f "$repo_root/$candidate" ]; then
    pr_template=true
    break
  fi
done

codeowners=false
for candidate in ".github/CODEOWNERS" "CODEOWNERS" "docs/CODEOWNERS"; do
  if [ -f "$repo_root/$candidate" ]; then
    codeowners=true
    break
  fi
done

hooks_path=''
if [ "$is_git" = true ]; then
  # The effective value, not the local one: a hooksPath set in the user's
  # global config still changes where Git looks, and the skill's acceptance
  # check reads the same command without flags.
  hooks_path=$(git config --get core.hooksPath 2>/dev/null)
fi

# Agent rule files. The rules live in one file and the other points at it, so
# the probes answer two questions: does the rules section exist (collab_section_file),
# and does CLAUDE.md carry the pointer section that sends an agent there.
claude_md=false
agents_md=false
collab_section_file=''
claude_pointer=false
for f in CLAUDE.md AGENTS.md; do
  if [ -f "$repo_root/$f" ]; then
    if [ "$f" = 'CLAUDE.md' ]; then claude_md=true; else agents_md=true; fi
    if [ -z "$collab_section_file" ] && grep -Eq '^##[[:space:]]+GitHub collaboration[[:space:]]*$' "$repo_root/$f" 2>/dev/null; then
      collab_section_file=$f
    fi
  fi
done
# An `@AGENTS.md` import counts as the pointer: Claude Code loads the imported
# file, which is a stronger guarantee than a sentence asking the agent to.
if [ "$claude_md" = true ] && grep -Eq '^##[[:space:]]+Agent instructions[[:space:]]*$|^[[:space:]]*@(\./)?AGENTS\.md[[:space:]]*$' "$repo_root/CLAUDE.md" 2>/dev/null; then
  claude_pointer=true
fi

# --- Stack ------------------------------------------------------------------
#
# An Xcode project wins over package.json when both are present. iOS apps
# written in React Native or Flutter carry a package.json for their JS
# toolchain, but the artifact that ships and needs signing is the Xcode
# target; the Node side is a build dependency of it. The evidence array still
# names the package.json so the human can see both and overrule the guess.

stack_kind=unknown
STACK_EVIDENCE=()
stack_release=''
stack_root=$repo_root

xcodeproj=$(find "$stack_root" -maxdepth 3 -type d -name '*.xcodeproj' \
  -not -path '*/.git/*' -not -path '*/node_modules/*' 2>/dev/null \
  | sort | sed -n '1p')

if [ -n "$xcodeproj" ]; then
  stack_kind=ios
  project_name=$(basename "$xcodeproj" .xcodeproj)
  STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="$project_name.xcodeproj"

  scheme=''
  scheme=''
  scheme_source=''
  if command -v xcodebuild >/dev/null 2>&1; then
    # xcodebuild -list prints targets, configurations and then schemes. The
    # first non-blank line after the Schemes: header is the first scheme.
    scheme=$(xcodebuild -list -project "$xcodeproj" 2>/dev/null \
      | awk '/^[[:space:]]*Schemes:/{found=1; next}
             found { line=$0; sub(/^[[:space:]]+/, "", line); sub(/[[:space:]]+$/, "", line);
                     if (length(line) > 0) { print line; exit } }')
    if [ -n "$scheme" ]; then
      scheme_source='xcodebuild -list'
    fi
  fi

  # A machine with only the command line tools fails inside xcodebuild with a
  # message on stderr and empty stdout. That is not the same answer as "the
  # project shares no schemes" — shared schemes are files in a known directory,
  # and reading them costs nothing.
  if [ -z "$scheme" ]; then
    for candidate in "$xcodeproj"/xcshareddata/xcschemes/*.xcscheme; do
      [ -f "$candidate" ] || continue
      scheme=$(basename "$candidate" .xcscheme)
      scheme_source='xcshareddata/xcschemes'
      break
    done
  fi

  if [ -n "$scheme" ]; then
    STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="scheme: $scheme ($scheme_source)"
  elif command -v xcodebuild >/dev/null 2>&1; then
    STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="no shared scheme (xcodebuild -list returned none and xcshareddata/xcschemes is empty)"
  else
    STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="scheme not probed (xcodebuild not installed)"
  fi

  # The build number lives in project.pbxproj; MARKETING_VERSION is the
  # human-facing version Xcode substitutes into Info.plist. The field only
  # says where a release is declared, not its value — the template decides.
  if [ -f "$xcodeproj/project.pbxproj" ] && grep -q 'MARKETING_VERSION' "$xcodeproj/project.pbxproj" 2>/dev/null; then
    stack_release='project.pbxproj:MARKETING_VERSION'
  fi

  if [ -f "$stack_root/package.json" ]; then
    STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="package.json also present (Node tooling, not the shipped target)"
  fi
else
  pkg="$stack_root/package.json"
  if [ -f "$pkg" ]; then
    stack_kind=node
    STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="package.json"

    # A lockfile is the only evidence of which package manager the project
    # actually uses. When two are present the project is mid-migration and
    # pnpm wins because its lockfile is the stricter claim; when none is
    # present, npm is the default that needs no install. The evidence string
    # names the lockfile, which is what the caller maps to the __PKG_MANAGER__
    # placeholder; the no-lockfile case says out loud that npm was assumed.
    if [ -f "$stack_root/pnpm-lock.yaml" ]; then
      STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="pnpm-lock.yaml"
    elif [ -f "$stack_root/package-lock.json" ]; then
      STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="package-lock.json"
    elif [ -f "$stack_root/yarn.lock" ]; then
      STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="yarn.lock"
    else
      STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="no lockfile (assuming npm)"
    fi

    if grep -Eq '"version"[[:space:]]*:' "$pkg" 2>/dev/null; then
      stack_release='package.json:version'
    fi
  fi
fi

if [ "$stack_kind" = unknown ]; then
  STACK_EVIDENCE[${#STACK_EVIDENCE[@]}]="no *.xcodeproj and no package.json under $stack_root"
fi

# --- Remote facts -----------------------------------------------------------
#
# The origin URL is used instead of asking gh to infer the repository. It is
# local, instant, and does not depend on network. gh would derive the same
# answer from the same remote anyway, and its inference fails in the same
# places (no remote, a remote that is not GitHub).

http_status() {
  # gh api -i prints the status line even on a 4xx and exits non-zero, so the
  # header survives where the body would be swallowed by --jq.
  gh api -i "$1" 2>/dev/null \
    | sed -n '1s/^HTTP\/[0-9.]* \([0-9][0-9][0-9]\).*/\1/p'
}

parse_remote_url() {
  local url=$1 host path
  case $url in
    *://*)
      # https://host/owner/repo, ssh://git@host/owner/repo, and the :port
      # form all collapse the same way once credentials are stripped.
      path=${url#*://}
      path=${path#*@}
      host=${path%%/*}
      path=${path#*/}
      ;;
    *@*:*)
      # scp-like: git@host:owner/repo
      path=${url#*@}
      host=${path%%:*}
      path=${path#*:}
      ;;
    *)
      return 1
      ;;
  esac
  path=${path%.git}
  path=${path%/}
  case $path in
    */*) ;;
    *) return 1 ;;
  esac
  printf '%s\t%s\n' "$host" "$path"
}

slug=''
remote_host=''
remote_usable=false
if [ "$is_git" = true ]; then
  remote_url=$(git config --get remote.origin.url 2>/dev/null)
  if [ -n "$remote_url" ]; then
    parsed=$(parse_remote_url "$remote_url")
    if [ -n "$parsed" ]; then
      remote_host=${parsed%%$'\t'*}
      slug=${parsed#*$'\t'}
    fi
  fi
fi

if [ -n "$slug" ]; then
  if [ "$gh_installed" != true ]; then
    DIAG "remote $remote_host/$slug not probed: gh is not installed"
  elif [ "$gh_authed" != true ]; then
    DIAG "remote $remote_host/$slug not probed: gh is not authenticated"
  else
    host_known=false
    if [ -n "$remote_host" ] && { [ "$remote_host" = "$gh_host" ] || printf '%s\n' "$gh_hosts" | grep -Fxq "$remote_host"; }; then
      host_known=true
    fi
    # The API calls below go to whichever host gh is authenticated against.
    # A GitLab or Bitbucket origin would otherwise be looked up on github.com
    # and reported as a missing repository, which would be a wrong fact.
    if [ "$host_known" = true ]; then
      remote_usable=true
    else
      DIAG "remote host $remote_host is not known to gh; skipping remote probes"
    fi
  fi
fi

repo_exists=false
visibility=''
default_branch=''
admin=''
if [ "$remote_usable" = true ]; then
  meta=$(gh api "repos/$slug" \
    --jq '[.visibility // "", .default_branch // "", (if (.permissions.admin == true) then "true" else "false" end)] | @tsv' 2>/dev/null)
  if [ $? -eq 0 ]; then
    repo_exists=true
    visibility=${meta%%$'\t'*}
    rest=${meta#*$'\t'}
    default_branch=${rest%%$'\t'*}
    admin=${rest#*$'\t'}
  else
    status=$(http_status "repos/$slug")
    DIAG "GET /repos/$slug failed${status:+ with HTTP $status}; reporting the repository as unreachable"
  fi
fi

branches_raw=''
branches_known=false
if [ "$repo_exists" = true ]; then
  branches_raw=$(gh api "repos/$slug/branches" --paginate --jq '.[].name' 2>/dev/null)
  if [ $? -eq 0 ]; then
    branches_known=true
  else
    DIAG "GET /repos/$slug/branches failed; branch facts unavailable"
  fi
fi

# Local branches are a fact of their own, not a fallback for a failed API call.
# A repository with no remote still has branches, and answering "no develop"
# from a probe that never ran is how a local develop/main repo gets talked into
# trunk on absence of evidence. Union them, local first, deduped.
local_branches_raw=''
if [ "$is_git" = true ]; then
  local_branches_raw=$(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)
fi
if [ -n "$local_branches_raw" ]; then
  if [ -n "$branches_raw" ]; then
    branches_raw=$(printf '%s\n%s\n' "$local_branches_raw" "$branches_raw" \
      | awk 'NF && !seen[$0]++')
  else
    branches_raw=$local_branches_raw
  fi
fi

develop_present=false
develop_known=false
develop_source=''
if [ "$branches_known" = true ]; then
  develop_known=true
  develop_source="source: GitHub API and local refs"
elif [ -n "$local_branches_raw" ]; then
  develop_known=true
  develop_source="source: local refs, no remote probed"
fi
if [ "$develop_known" = true ] && printf '%s\n' "$branches_raw" | grep -Fxq 'develop'; then
  develop_present=true
fi

# How far HEAD is from the remote copy of the branch checked out. The role scan
# reads the working tree, so a workflow that exists only on the remote looks
# missing and would be written a second time. The comparison is against the
# branch's upstream, else origin/<current branch>, and only then the default
# branch: under develop/main the default is often `main`, and comparing a
# develop checkout with it measures the gap between two long-lived branches,
# not whether this tree is current. `compared_to` names the ref used.
ahead=''
behind=''
compared_to=''
if [ "$is_git" = true ]; then
  compared_to=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)
  if [ -z "$compared_to" ]; then
    current_branch=$(git branch --show-current 2>/dev/null)
    if [ -n "$current_branch" ] && git rev-parse --verify --quiet "refs/remotes/origin/$current_branch" >/dev/null 2>&1; then
      compared_to="origin/$current_branch"
    elif [ -n "$default_branch" ] && git rev-parse --verify --quiet "refs/remotes/origin/$default_branch" >/dev/null 2>&1; then
      compared_to="origin/$default_branch"
    fi
  fi
  if [ -n "$compared_to" ]; then
    counts=$(git rev-list --left-right --count "HEAD...$compared_to" 2>/dev/null)
    ahead=$(printf '%s' "$counts" | awk '{print $1}')
    behind=$(printf '%s' "$counts" | awk '{print $2}')
  fi
fi

# One reason string for every remote fact that could not be read, so the
# evidence says why instead of always blaming the network. It is only used
# when a branch or commit probe did not run or failed.
probe_block_reason=''
if [ "$is_git" != true ]; then
  probe_block_reason="not a git repository"
elif [ -z "$slug" ]; then
  probe_block_reason="no GitHub origin remote"
elif [ "$gh_installed" != true ]; then
  probe_block_reason="gh is not installed"
elif [ "$gh_authed" != true ]; then
  probe_block_reason="gh is not authenticated"
elif [ "$remote_usable" != true ]; then
  probe_block_reason="remote host $remote_host is not known to gh"
elif [ "$repo_exists" != true ]; then
  probe_block_reason="the remote repository is not reachable through the API"
fi

# Commits are counted by author identity, not with /contributors: that
# endpoint is cumulative history and would credit someone who has not touched
# the repository in years. The window is 90 days because the design's branch
# rule uses it, and the identity falls back to the commit email when the
# author has no GitHub account linked — otherwise an active committer using an
# unlinked address would silently not count, which is exactly the case where
# two authors exist but only one login does.
since=$(date -u -v-90d '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)
if [ -z "$since" ]; then
  # GNU date, for anyone running this outside macOS.
  since=$(date -u -d '90 days ago' '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)
fi

fetch_authors() {
  # One line per commit, not per author; the caller dedupes and counts.
  gh api "$1" --paginate --jq '.[] | (.author.login // .commit.author.email // "unknown-author")' 2>/dev/null
}

contributors=''
main_commits=''
main_authors=''
if [ "$repo_exists" = true ] && [ -n "$since" ]; then
  commits_url="repos/$slug/commits?since=$since&per_page=100"
  if [ -n "$default_branch" ]; then
    # The default branch is read on purpose. Counting every branch would
    # credit the same person twice for one change that reached both the
    # feature branch and main, and the number is used to judge how many
    # people are actually around.
    commits_url="$commits_url&sha=$default_branch"
  fi
  authors_raw=$(fetch_authors "$commits_url")
  if [ $? -eq 0 ]; then
    main_commits=$(printf '%s\n' "$authors_raw" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')
    contributors=$(printf '%s\n' "$authors_raw" | sed '/^[[:space:]]*$/d' | sort -u | wc -l | tr -d ' ')
    main_authors=$contributors
  else
    DIAG "GET $commits_url failed; contributor count unavailable"
  fi
fi

develop_commits=''
develop_authors=''
develop_probed=false
if [ "$repo_exists" = true ] && [ "$develop_present" = true ] && [ -n "$since" ]; then
  dev_url="repos/$slug/commits?since=$since&per_page=100&sha=develop"
  dev_authors_raw=$(fetch_authors "$dev_url")
  if [ $? -eq 0 ]; then
    develop_probed=true
    develop_commits=$(printf '%s\n' "$dev_authors_raw" | sed '/^[[:space:]]*$/d' | wc -l | tr -d ' ')
    develop_authors=$(printf '%s\n' "$dev_authors_raw" | sed '/^[[:space:]]*$/d' | sort -u | wc -l | tr -d ' ')
  else
    DIAG "GET $dev_url failed; develop activity unavailable"
  fi
fi

# --- Capability probe -------------------------------------------------------
#
# Exactly one capability is probed: whether rulesets can be enforced. That one
# endpoint decides branch protection and required status checks as well,
# because GitHub applies the same plan threshold to all three. Reading
# .plan.name would be tempting and wrong: GitHub documents `plan` as a
# required object without enumerating its values, the API examples still carry
# the legacy string "Medium", and behavior on EMU and GHE.com is undocumented.
# A 200 from this URL is evidence; a plan name is a guess.
#
# Everything else (environment reviewers, auto-merge) is deliberately not
# predicted here. Those are tried at write time so the 403 or 422 text can be
# quoted instead of inferred from the same unreliable plan information.

can_enforce=false
can_enforce_why=''
rulesets_raw=''
if [ -n "$slug" ] && [ "$remote_usable" = true ]; then
  rulesets_raw=$(gh api "repos/$slug/rulesets" --paginate --jq '.[].name' 2>/dev/null)
  if [ $? -eq 0 ]; then
    can_enforce=true
    can_enforce_why="GET /repos/$slug/rulesets -> 200"
  else
    # `gh api --jq` writes the JSON error body to stdout even when it exits
    # non-zero, so the assignment above captured an object where a list of
    # names belongs. Drop it: a plan-upgrade message is not a ruleset name.
    rulesets_raw=''
    code=$(http_status "repos/$slug/rulesets")
    can_enforce=false
    if [ -z "$code" ]; then
      can_enforce_why="GET /repos/$slug/rulesets -> request failed before an HTTP response"
    elif [ "$code" = "403" ]; then
      can_enforce_why="GET /repos/$slug/rulesets -> 403 (most often a private repository on a plan without rulesets; a public repository answers 200 to anyone who can read it)"
    elif [ "$code" = "404" ]; then
      can_enforce_why="GET /repos/$slug/rulesets -> 404 (repository not found or not readable)"
    else
      can_enforce_why="GET /repos/$slug/rulesets -> $code"
    fi
  fi
else
  can_enforce_why="not probed: $probe_block_reason"
fi

# --- Branch model -----------------------------------------------------------
#
# The rule from design §3, in order: a workflow that deploys on push to
# develop, or an environment develop triggers, is strong positive evidence and
# settles it without asking. A develop branch that is active and has at least
# two authors is a recommendation, offered once by the caller. A develop
# branch with no commits in 90 days is a zombie: trunk, with the observation
# stated. No develop branch is trunk. Running out of evidence is trunk too,
# because choosing develop wrongly is invisible and only pays off when a real
# staging environment exists, and guessing "develop is safer" is an illusion.
#
# The workflow scan is textual and therefore coarse. It requires the file to
# mention push, a branch list containing develop, and a deploy-like run or
# uses line. It will miss a deploy hidden behind a local script name and it can
# be fooled by a branch list mentioned in a trailing comment. That is tolerable
# because the product of this section is a sentence a human can overturn, not a
# gate.

deploy_file=''
env_file=''
if [ -d "$workflows_dir" ]; then
  for wf in "$workflows_dir"/*.yml "$workflows_dir"/*.yaml; do
    [ -f "$wf" ] || continue
    body=$(grep -v '^[[:space:]]*#' "$wf" 2>/dev/null)
    case $body in *develop*) ;; *) continue ;; esac
    printf '%s\n' "$body" | grep -Eq '^[[:space:]]*(push:|on:[[:space:]]*push|[[:space:]]*-[[:space:]]*push)' || continue

    branches_develop=false
    if printf '%s\n' "$body" | grep -Eq 'branches:[^#]*\[[^]]*develop'; then
      branches_develop=true
    elif printf '%s\n' "$body" | grep -Eq "^[[:space:]]*-[[:space:]]*[\"']?develop[\"']?[[:space:]]*(#.*)?$"; then
      branches_develop=true
    fi
    [ "$branches_develop" = true ] || continue

    if [ -z "$deploy_file" ] && printf '%s\n' "$body" \
        | grep -E '^[[:space:]]*(-[[:space:]]*)?(run|uses):' \
        | grep -Eiq 'deploy|publish|gh-pages|upload-pages|kubectl|helm|terraform|ansible|gcloud|firebase|vercel|netlify|flyctl|docker push|gh-release|deploy-pages|cloudflare|wrangler'; then
      deploy_file=$(basename "$wf")
    fi
    if [ -z "$env_file" ] && printf '%s\n' "$body" | grep -Eq '^[[:space:]]*environment:'; then
      env_file=$(basename "$wf")
    fi
  done
fi

suggested=trunk
EVIDENCE=()

case "$develop_known" in
  true)
    if [ "$develop_present" = true ]; then
      EVIDENCE[${#EVIDENCE[@]}]="develop branch: present ($develop_source)"
    else
      EVIDENCE[${#EVIDENCE[@]}]="develop branch: absent ($develop_source)"
    fi
    ;;
  false)
    EVIDENCE[${#EVIDENCE[@]}]="develop branch: not probed ($probe_block_reason)"
    ;;
esac

if [ -n "$deploy_file" ]; then
  EVIDENCE[${#EVIDENCE[@]}]="deploy job on develop: .github/workflows/$deploy_file triggers on push to a branch list containing develop and runs a deploy-like step"
else
  if [ -d "$workflows_dir" ]; then
    EVIDENCE[${#EVIDENCE[@]}]="no deploy job on develop (.github/workflows/*.yml scanned: none has a push trigger listing develop plus a deploy step)"
  else
    EVIDENCE[${#EVIDENCE[@]}]="no deploy job on develop (there is no .github/workflows directory)"
  fi
fi

if [ -n "$env_file" ]; then
  EVIDENCE[${#EVIDENCE[@]}]="environment on develop: .github/workflows/$env_file declares environment: and triggers on develop"
elif [ -d "$workflows_dir" ]; then
  EVIDENCE[${#EVIDENCE[@]}]="no environment triggered by develop (no workflow with both an environment: key and a develop trigger)"
else
  EVIDENCE[${#EVIDENCE[@]}]="no environment triggered by develop (there is no .github/workflows directory)"
fi

if [ "$develop_probed" = true ]; then
  EVIDENCE[${#EVIDENCE[@]}]="develop: $develop_commits commit(s) from $develop_authors distinct author(s) in the last 90 days (GET /repos/$slug/commits?sha=develop&since=$since)"
elif [ "$develop_present" = true ]; then
  EVIDENCE[${#EVIDENCE[@]}]="develop activity: not measured (GET /repos/$slug/commits?sha=develop failed)"
fi

if [ -n "$main_authors" ]; then
  EVIDENCE[${#EVIDENCE[@]}]="default branch${default_branch:+ $default_branch}: $main_commits commit(s) from $main_authors distinct author(s) in the last 90 days (GET /repos/$slug/commits?since=$since)"
elif [ -n "$probe_block_reason" ]; then
  EVIDENCE[${#EVIDENCE[@]}]="default branch activity: not measured ($probe_block_reason)"
else
  EVIDENCE[${#EVIDENCE[@]}]="default branch activity: not measured (GET /repos/$slug/commits failed)"
fi

if [ -n "$deploy_file" ]; then
  suggested=develop-main
elif [ -n "$env_file" ]; then
  suggested=develop-main
elif [ "$develop_present" = true ]; then
  if [ "$develop_probed" != true ]; then
    suggested=trunk
  elif [ "$develop_commits" -eq 0 ]; then
    suggested=trunk
    EVIDENCE[${#EVIDENCE[@]}]="develop looks abandoned: the commit probe returned 0 commits in the last 90 days, so a second long-lived branch is not buying anything today"
  elif [ "$develop_authors" -ge 2 ]; then
    suggested=develop-main
  else
    suggested=trunk
  fi
else
  suggested=trunk
fi

# --- Assemble ---------------------------------------------------------------
#
# The keys and their order follow design §4. `exists` means "a GitHub
# repository was reachable through the API", so a local-only repository and a
# 404 both read as false; the caller's action is the same in both cases — write
# local files, skip remote writes — and the diagnostics on stderr carry the
# distinction for a human. Fields whose value was not measured stay null.

branches_json=$(printf '%s\n' "$branches_raw" | json_array_from_lines)
workflows_json=$(printf '%s\n' "$workflows_raw" | json_array_from_lines)
rulesets_json=$(printf '%s\n' "$rulesets_raw" | json_array_from_lines)
evidence_json=$(for e in "${EVIDENCE[@]}"; do printf '%s\n' "$e"; done | json_array_from_lines)
stack_evidence_json=$(for e in "${STACK_EVIDENCE[@]}"; do printf '%s\n' "$e"; done | json_array_from_lines)

exit_code=0
if [ "$gh_installed" != true ]; then
  exit_code=3
elif [ "$gh_authed" != true ]; then
  exit_code=4
elif [ "$is_git" != true ]; then
  exit_code=2
fi

printf '{\n'
printf '  "gh": { "installed": %s, "authenticated": %s, "host": %s },\n' \
  "$(json_bool "$gh_installed")" "$(json_bool "$gh_authed")" "$(json_str "$gh_host")"
printf '  "repo": {\n'
printf '    "is_git": %s,\n' "$(json_bool "$is_git")"
printf '    "slug": %s,\n' "$(json_str_or_null "$slug")"
printf '    "exists": %s,\n' "$(json_bool "$repo_exists")"
printf '    "visibility": %s,\n' "$(json_str_or_null "$visibility")"
printf '    "default_branch": %s,\n' "$(json_str_or_null "$default_branch")"
printf '    "ahead": %s, "behind": %s, "compared_to": %s,\n' "$(json_num_or_null "$ahead")" "$(json_num_or_null "$behind")" "$(json_str_or_null "$compared_to")"
if [ -n "$admin" ]; then
  printf '    "admin": %s,\n' "$(json_bool "$admin")"
else
  printf '    "admin": null,\n'
fi
printf '    "contributors": %s\n' "$(json_num_or_null "$contributors")"
printf '  },\n'
printf '  "branch_model": { "suggested": %s, "evidence": %s },\n' \
  "$(json_str "$suggested")" "$evidence_json"
printf '  "capabilities": { "can_enforce": %s, "can_enforce_why": %s },\n' \
  "$(json_bool "$can_enforce")" "$(json_str "$can_enforce_why")"
printf '  "existing": {\n'
printf '    "branches": %s,\n' "$branches_json"
printf '    "workflows": %s,\n' "$workflows_json"
printf '    "workflow_roles": { "title": %s, "branch_source": %s, "tests": %s, "merge": %s },\n' \
  "$(printf '%s\n' $title_checks | json_array_from_lines)" \
  "$(printf '%s\n' $branch_checks | json_array_from_lines)" \
  "$(printf '%s\n' $test_workflows | json_array_from_lines)" \
  "$(printf '%s\n' $merge_automation | json_array_from_lines)"
printf '    "merge_jobs": %s,\n' "$(printf '%s\n' $merge_jobs | json_array_from_lines)"
printf '    "ci_trigger": %s,\n' "$(json_str_or_null "$ci_trigger")"
printf '    "rulesets": %s,\n' "$rulesets_json"
printf '    "pr_template": %s,\n' "$(json_bool "$pr_template")"
printf '    "codeowners": %s,\n' "$(json_bool "$codeowners")"
printf '    "claude_md": %s,\n' "$(json_bool "$claude_md")"
printf '    "agents_md": %s,\n' "$(json_bool "$agents_md")"
printf '    "collab_section_file": %s,\n' "$(json_str_or_null "$collab_section_file")"
printf '    "claude_pointer": %s,\n' "$(json_bool "$claude_pointer")"
printf '    "hooks_path": %s\n' "$(json_str_or_null "$hooks_path")"
printf '  },\n'
printf '  "stack": { "kind": %s, "evidence": %s, "release": %s }\n' \
  "$(json_str "$stack_kind")" "$stack_evidence_json" "$(json_str_or_null "$stack_release")"
printf '}\n'

DIAG "stack=$stack_kind branch_model=$suggested can_enforce=$can_enforce exit=$exit_code"
exit "$exit_code"
