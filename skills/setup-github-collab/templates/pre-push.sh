#!/bin/sh
# Installed as .githooks/pre-push, with the executable bit set and
# `git config core.hooksPath .githooks` so it runs.
#
# It refuses a push whose destination is a long-lived branch. That is all it
# does, and it is worth being clear about what that is worth: `git push
# --no-verify` skips every client-side hook, a collaborator whose clone lacks
# this file is unaffected, and a push made through the GitHub UI never consults
# it at all. This is a guard against the mistake you make at 2am, not a gate
# against someone who means it. The gate is a repository ruleset.
#
# Being a guard is enough reason to keep it local and cheap: no network call, no
# `gh` dependency, nothing to authenticate. It fires before the push leaves the
# machine, which is the only moment the mistake is still free to fix.
#
# Git feeds one line per ref to stdin:
#   <local ref> <local sha> <remote ref> <remote sha>
# An all-zero local sha means a deletion, which is also refused here: deleting
# a long-lived branch is exactly the accident this exists to prevent.

protected="__BRANCHES__"

status=0

while read -r local_ref local_sha remote_ref remote_sha || [ -n "$remote_ref" ]; do
  [ -z "$remote_ref" ] && continue

  # `for word in $list` with an unquoted expansion is the portable split; it is
  # safe because the list above is branch refs, which cannot contain spaces.
  for branch in $protected; do
    if [ "$remote_ref" = "$branch" ]; then
      action="push"
      [ "$local_sha" = "0000000000000000000000000000000000000000" ] && action="delete"

      echo "" >&2
      echo "pre-push: refusing to $action $branch from this machine." >&2
      echo "" >&2
      echo "  $branch is a long-lived branch; changes reach it through a pull request." >&2
      echo "  Push your work to a feature branch and open a PR instead:" >&2
      echo "" >&2
      echo "    git push origin HEAD" >&2
      echo "" >&2
      echo "  If you are certain, \`git push --no-verify\` bypasses this hook." >&2
      status=1
    fi
  done
done

exit $status
