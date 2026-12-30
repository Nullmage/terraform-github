#!/usr/bin/env bash
# Tests risk.sh with a fake gh, so it never contacts GitHub. The fake returns what gh would
# return after --jq, so the jq filters themselves are not tested.
set -euo pipefail
cd "$(dirname "$0")"
source ./test-helpers.sh

# shellcheck disable=SC2329 # risk.sh calls it
gh() {
  case "$*" in
    *"/files "*) printf '%b' "$FILES" ;;
    *"/commits "*commit.message*) printf '%b' "$MESSAGE" ;;
    *"/commits "*) if [[ $OTHERS == error ]]; then return 1; fi; printf '%s' "$OTHERS" ;;
    *"--jq .additions + .deletions") echo "$LINES_CHANGED" ;;
    *"/labels --jq "*) printf '%b' "$LABELS" ;;
    *"/rules/branches/"*) printf '%b' "$REQUIRED_CHECKS" ;;
    "pr view "*) echo "$ENABLED_BY" ;;
    "api "*"/labels -f "* | "api -X DELETE "* | "pr merge "*) echo "$*" >> "$CALLS" ;;
    *) echo "Unexpected call: gh $*" >&2; return 1 ;;
  esac
}
export -f gh

CALLS=$(mktemp)
trap 'rm -f "$CALLS"' EXIT
export CALLS FILES='' MESSAGE='' OTHERS='' LINES_CHANGED=0 LABELS='' ENABLED_BY='' REQUIRED_CHECKS=''

# A person's PR. Arguments: expected level, changed lines, then "<deleted lines> <path>" each.
person() {
  local expected=$1 lines=$2 files='' file
  shift 2
  for file in "$@"; do files+="${file/ /\\t}\n"; done
  expect "person, $lines lines: $*" "$expected" \
    "$(OTHERS=abc FILES=$files LINES_CHANGED=$lines bash risk.sh classify 1)"
}

# A PR with only Dependabot's commits. Arguments: expected level, the update types separated
# by spaces ("none" leaves it out), then paths.
dependabot() {
  local expected=$1 types=$2 message='Bump\n\n---\nupdated-dependencies:\n' files='' type path
  for type in $types; do
    message+='- dependency-name: a\n  dependency-version: 1.0.0\n'
    if [[ $type != none ]]; then message+="  update-type: version-update:semver-$type\n"; fi
  done
  shift 2
  for path in "$@"; do files+="9\t$path\n"; done
  expect "dependabot, $types: $*" "$expected" \
    "$(MESSAGE=$message FILES=$files LINES_CHANGED=900 bash risk.sh classify 1)"
}

person green 49 '3 README.md' '0 docs/organizations.md' '1 owner.tfvars.example'
person green 20 '0 tests/repository.tftest.hcl'
person yellow 20 '1 tests/repository.tftest.hcl'
person yellow 50 '0 README.md'
person yellow 400 '0 README.md'
person red 401 '0 README.md'
person yellow 2 '1 modules/repository/main.tf'
person yellow 2 '1 README.md' '1 main.tf'
person yellow 2 '1 .terraform.lock.hcl'
for path in .github/workflows/ci.yml .github/scripts/risk.sh .github/review/agy-settings.json .pre-commit-config.yaml \
  CLAUDE.md docs/CLAUDE.md GEMINI.md docs/GEMINI.md AGENTS.md docs/AGENTS.md REVIEW.md \
  .claude/settings.json docs/.claude/settings.json \
  .gemini/settings.json docs/.gemini/settings.json \
  .agents/hooks.json docs/.agents/hooks.json \
  defaults.repository.auto.tfvars providers.tf versions.tf modules/environment/versions.tf \
  modules/repository/rulesets.tf modules/repository/security.tf modules/repository/actions.tf \
  modules/organization/members.tf modules/organization/teams.tf; do
  person red 2 '0 README.md' "1 $path"
done

lock=.terraform.lock.hcl
dependabot green patch $lock
dependabot green 'patch patch' $lock
dependabot yellow minor $lock
dependabot yellow 'patch minor' $lock
dependabot yellow 'patch none' $lock
dependabot yellow '' $lock
dependabot red 'patch major' $lock
dependabot yellow patch $lock package.json
dependabot yellow patch README.md
dependabot yellow patch modules/repository/$lock
dependabot red patch .pre-commit-config.yaml
dependabot red patch $lock versions.tf
dependabot red patch .github/workflows/ci.yml

# Arguments: expected level, current levels, new level, who enabled auto-merge, and whether
# auto-merge must be turned off. Afterwards, the PR must have only the label of the expected
# level.
raise() {
  local name="raise ${2:-unlabelled} to $3, auto-merge by ${4:-nobody}" labels='' off=no label removed=''
  for label in $2; do
    labels+="$label\n"
    if [[ $label != "$1" ]]; then removed+="risk%3A%20$label "; fi
  done
  : > "$CALLS"
  expect "$name" "$1" "$(LABELS=$labels ENABLED_BY=$4 bash risk.sh raise 1 "$3")"
  if grep -q -- '--disable-auto' "$CALLS"; then off=yes; fi
  expect "$name, turned off" "$5" "$off"
  expect "$name, label added" "risk: $1" "$(sed -n 's/.*labels\[\]=\(risk: [a-z]*\).*/\1/p' "$CALLS")"
  expect "$name, labels removed" "$removed" "$(sed -n 's/^api -X DELETE .*\/labels\/\([^ ]*\).*/\1/p' "$CALLS" | tr '\n' ' ')"
}

raise green '' green app/github-actions no
raise yellow green yellow app/github-actions yes
raise yellow green yellow someone no
raise red red green app/github-actions yes
raise red yellow red '' no
raise yellow yellow yellow '' no
raise red 'green red' yellow '' no

expect 'raise to an unknown level is accepted' no "$(succeeds bash risk.sh raise 1 purple)"

expect "only-dependabot with only Dependabot's commits" yes "$(OTHERS='' succeeds bash risk.sh only-dependabot 1)"
expect 'only-dependabot with a commit by someone else' no "$(OTHERS=abc succeeds bash risk.sh only-dependabot 1)"
expect 'only-dependabot when GitHub fails' no "$(OTHERS=error succeeds bash risk.sh only-dependabot 1)"

# Arguments: name, the required checks, whether it succeeds, and the expected merge call.
enable_auto_merge() {
  : > "$CALLS"
  expect "enable-auto-merge $1 succeeds" "$3" \
    "$(REQUIRED_CHECKS=$2 succeeds bash risk.sh enable-auto-merge 1 main abc123)"
  expect "enable-auto-merge $1, merge call" "$4" "$(cat "$CALLS")"
}

enable_auto_merge 'with all checks' 'check\nrisk\nreviewed\n' yes 'pr merge 1 --auto --squash --match-head-commit abc123'
enable_auto_merge 'without risk' 'check\nreviewed\n' no ''
enable_auto_merge 'without check' 'risk\nreviewed\n' no ''
enable_auto_merge 'without reviewed' 'check\nrisk\n' no ''

exit "$failed"
