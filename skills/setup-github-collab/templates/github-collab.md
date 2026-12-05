# GitHub collaboration

<!--
Written by setup-github-collab. A rerun reads the block at the end and treats
every answer there as settled: it fills gaps, updates the decisions that
changed, and leaves the prose alone, except a statement it wrote that the
current facts disprove. Delete the block to force a full run.
-->

## Branch model

<!-- One paragraph: which model, the evidence that decided it, and the
     condition that would flip it. Keep the evidence verbatim; "no develop"
     is a conclusion, `404 Not Found` is what a later reader can check. -->

## Deliberately off

<!-- One line per thing not set up, and the reason, so a later reader does not
     "fix" it as an oversight. Examples: no develop branch, linked-issue check
     off, no CODEOWNERS. A repository convention kept against the template — an
     existing commit-type set, a merge method a workflow depends on, a
     hand-written workflow doc left in place — goes here too, with the reason. -->

## Rerunning

<!-- What a rerun touches and what it leaves alone. One or two sentences. -->

```yaml
branch_model: trunk          # trunk | develop-main
ci_tier: every-pr            # every-pr | release-prs-only | push-only | none
require_linked_issue: false  # true | false
required_checks: []          # job names a ruleset requires, as GitHub reports them
agent_rules: agents-md       # agents-md | claude-md | none
```
