#!/usr/bin/env bash
# The risk level of a pull request: green, yellow or red. The workflow pull-request.yml
# uses it, and the README explains the levels.
#
#   risk.sh classify <pr>                        print the level that follows from the changes
#   risk.sh raise <pr> <level>                   label the PR, but never lower its level; print the result
#   risk.sh only-dependabot <pr>                 succeed if all commits are Dependabot's
#   risk.sh stop-auto-merge <pr>                 turn off auto-merge, if the workflow turned it on
#   risk.sh enable-auto-merge <pr> <base> <sha>  turn on auto-merge after checking required checks
set -euo pipefail

repo="repos/${GITHUB_REPOSITORY:-{owner\}/{repo\}}"

rank() {
  case "$1" in
    green) echo 1 ;;
    yellow) echo 2 ;;
    red) echo 3 ;;
    *) echo "Unknown risk level: '$1'" >&2; return 1 ;;
  esac
}

highest() {
  local a b
  a=$(rank "$1")
  b=$(rank "$2")
  if ((a >= b)); then echo "$1"; else echo "$2"; fi
}

# Arguments: path, deleted lines.
file_level() {
  case "$1" in
    # What runs in CI, configures AI reviews, or sets the defaults, permissions and providers.
    .github/* | .pre-commit-config.yaml | .claude/* | */.claude/* | CLAUDE.md | */CLAUDE.md | .gemini/* | */.gemini/* | GEMINI.md | */GEMINI.md | .agents/* | */.agents/* | AGENTS.md | */AGENTS.md | REVIEW.md) echo red ;;
    defaults.*.auto.tfvars | providers.tf | versions.tf | modules/*/versions.tf) echo red ;;
    modules/*/rulesets.tf | modules/*/security.tf | modules/*/actions.tf) echo red ;;
    modules/*/members.tf | modules/*/teams.tf) echo red ;;
    *.md | docs/* | LICENSE | *.example) echo green ;;
    # Only additions: a changed test may hide a change in behaviour.
    tests/*) if (($2 == 0)); then echo green; else echo yellow; fi ;;
    *) echo yellow ;;
  esac
}

# Reads Dependabot's commit messages, which end with metadata for each dependency.
update_level() {
  local messages names types
  messages=$(cat)
  names=$(grep -c '^- dependency-name:' <<<"$messages" || true)
  types=$(grep -oE '^ +update-type: version-update:semver-(major|minor|patch)' <<<"$messages" || true)
  if grep -q 'major$' <<<"$types"; then
    echo red
  elif ((names > 0)) && (($(grep -c 'patch$' <<<"$types" || true) == names)); then
    echo green
  else
    echo yellow
  fi
}

# The commits that aren't Dependabot's. Anyone can put its name on a commit, and a signature is
# the committer's, so it must be GitHub's own: web-flow, which commits for Dependabot.
other_commits() {
  gh api --paginate "$repo/pulls/$1/commits" \
    --jq '.[] | select(.author.login != "dependabot[bot]" or .committer.login != "web-flow"
      or (.commit.verification.verified | not)) | .sha'
}

only_dependabot() {
  local others
  others=$(other_commits "$1")
  [[ -z $others ]]
}

classify() {
  local pr=$1 level=green files lines others path deletions
  # shellcheck disable=SC2016 # $d is a jq variable
  files=$(gh api --paginate "$repo/pulls/$pr/files" \
    --jq '.[] | .deletions as $d | (.filename, .previous_filename // empty) | "\($d)\t\(.)"')

  others=$(other_commits "$pr")
  if [[ -z $others ]]; then
    level=$(gh api --paginate "$repo/pulls/$pr/commits" --jq '.[].commit.message' | update_level)
    # Only the provider lock file can be green, whatever its size. No one looks at these PRs.
    while IFS=$'\t' read -r deletions path; do
      if [[ $path != .terraform.lock.hcl ]]; then
        level=$(highest "$level" yellow)
        level=$(highest "$level" "$(file_level "$path" "$deletions")")
      fi
    done <<<"$files"
    echo "$level"
    return
  fi

  while IFS=$'\t' read -r deletions path; do
    level=$(highest "$level" "$(file_level "$path" "$deletions")")
  done <<<"$files"

  lines=$(gh api "$repo/pulls/$pr" --jq '.additions + .deletions')
  if ((lines > 400)); then
    level=red
  elif ((lines >= 50)); then
    level=$(highest "$level" yellow)
  fi
  echo "$level"
}

stop_auto_merge() {
  local enabled_by
  enabled_by=$(gh pr view "$1" --json autoMergeRequest --jq '.autoMergeRequest.enabledBy.login // ""')
  if [[ $enabled_by == *github-actions* ]]; then
    gh pr merge "$1" --disable-auto >&2
  fi
}

enable_auto_merge() {
  local pr=$1 base=$2 sha=$3 required check
  # Without required checks, GitHub would merge right away.
  required=$(gh api "$repo/rules/branches/$base" \
    --jq '.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context')
  for check in check risk reviewed; do
    if ! grep -qx "$check" <<<"$required"; then
      echo "::error::'$check' must be a required status check on $base"
      return 1
    fi
  done
  # Fails if there was a push during the review. Add the label to try again.
  gh pr merge "$pr" --auto --squash --match-head-commit "$sha"
}

raise() {
  local pr=$1 level=$2 labels label
  rank "$level" >/dev/null
  labels=$(gh api "$repo/issues/$pr/labels" --jq '.[].name | select(startswith("risk: ")) | ltrimstr("risk: ")')
  for label in $labels; do
    level=$(highest "$level" "$label")
  done

  if [[ $level != green ]]; then stop_auto_merge "$pr"; fi

  gh api "$repo/issues/$pr/labels" -f "labels[]=risk: $level" --silent
  for label in $labels; do
    if [[ $label != "$level" ]]; then
      gh api -X DELETE "$repo/issues/$pr/labels/risk%3A%20$label" --silent
    fi
  done
  echo "$level"
}

case "${1:-}" in
  classify) classify "$2" ;;
  raise) raise "$2" "$3" ;;
  only-dependabot) only_dependabot "$2" ;;
  stop-auto-merge) stop_auto_merge "$2" ;;
  enable-auto-merge) enable_auto_merge "$2" "$3" "$4" ;;
  *) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
