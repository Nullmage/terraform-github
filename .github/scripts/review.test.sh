#!/usr/bin/env bash
# Tests review.sh offline with a temporary git repo and fake gh/agy commands.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REVIEW_SH="$SCRIPT_DIR/review.sh"
source "$SCRIPT_DIR/test-helpers.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# shellcheck disable=SC2329 # review.sh calls it
gh() {
  case "$*" in
    "api "*"/pulls/"*"/comments --input - --silent")
      if [[ -n $FAIL_INLINE ]]; then return 1; fi
      cat >> "$INLINE_POSTS"
      ;;
    "api --paginate "*"/issues/"*"/comments "*) printf '%s' "$COMMENTS_JSONL" ;;
    "api --paginate "*"/pulls/"*"/comments "*) ;;
    "api "*"/pulls/"*" --jq "*) printf '# Title\n\nBody\n' ;;
    "api graphql --silent -f id="*"classifier: OUTDATED"*) echo "${5#id=}" >> "$COLLAPSED" ;;
    "pr comment "*) cat > "$SUMMARY_BODY" ;;
    *) echo "Unexpected call: gh $*" >&2; return 1 ;;
  esac
}

# shellcheck disable=SC2329 # review.sh calls it
agy() {
  printf '%s\n' "$@" > "$AGY_ARGS"
  printf '%s' "${AGY_STDOUT:-}"
  return "${AGY_EXIT:-0}"
}
export -f gh agy

export GITHUB_REPOSITORY="owner/repo"
export PR="42"
export RUNNER_TEMP="$TMP/runner"
export INLINE_POSTS="$TMP/inline-posts.jsonl"
export COLLAPSED="$TMP/collapsed.txt"
export SUMMARY_BODY="$TMP/summary.md"
export AGY_ARGS="$TMP/agy-args.txt"
export COMMENTS_JSONL=""
export FAIL_INLINE=""
export AGY_STDOUT=""
export AGY_EXIT=0
mkdir -p "$RUNNER_TEMP"

# Set up a small git repository with base -> mid -> head plus an unrelated force-push commit.
REPO="$TMP/repo"
git init -q "$REPO"
git_commit() { # line to add to a.txt, message; prints the new commit's SHA
  echo "$1" >> "$REPO/a.txt"
  git -C "$REPO" add a.txt
  git -C "$REPO" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m "$2"
  git -C "$REPO" rev-parse HEAD
}
base_sha=$(git_commit one base)
mid_sha=$(git_commit two mid)
head_sha=$(git_commit three head)
git -C "$REPO" checkout -q -b alt "$base_sha"
force_sha=$(git_commit other force)
git -C "$REPO" checkout -q "$head_sha"

export BASE_SHA="$base_sha"
export HEAD_SHA="$head_sha"

# --- collect-context --------------------------------------------------------
run_collect() {
  local out="$TMP/github-output.txt"
  : > "$out"
  rm -rf "$REPO/review-context"
  (cd "$REPO" && GITHUB_OUTPUT="$out" bash "$REVIEW_SH" collect-context)
}

review_comment() { # marker, sha, id (optional)
  jq -nc --arg marker "$1" --arg sha "$2" --arg id "${3:-}" \
    '{$id, author: "github-actions[bot]", body: "Old\n\n<!-- \($marker) \($sha) -->"}'
}

run_collect
out_text=$(cat "$TMP/github-output.txt")
expect_contains "collect defaults provider" "provider=gemini" "$out_text"
expect_contains "collect defaults model" "model=gemini-4-neon-high" "$out_text"
expect "collect defaults effort to empty" "yes" "$(succeeds grep -qx 'effort=' "$TMP/github-output.txt")"
expect "collect derives the Claude schema" '["summary","risk","reason"] ["summary","risk","reason"]' \
  "$(sed -n 's/^claude_schema=//p' "$TMP/github-output.txt" | jq -r '"\(.required) \(.properties | keys_unsorted)"')"
expect_contains "collect round 1" "round=1" "$out_text"
expect_contains "collect full range" "range=$base_sha..$head_sha" "$out_text"
expect_contains "collect new range on round 1" "new=$base_sha..$head_sha" "$out_text"
expect "collect wrote pr.diff" "yes" "$(succeeds test -s "$REPO/review-context/pr.diff")"
expect "collect wrote files.txt" "a.txt" "$(cat "$REPO/review-context/files.txt")"

# Prior review by claude-review marker -> round 2, incremental range.
COMMENTS_JSONL=$(review_comment claude-review "$mid_sha")
run_collect
out_text=$(cat "$TMP/github-output.txt")
expect_contains "collect round 2" "round=2" "$out_text"
expect_contains "collect incremental range" "new=$mid_sha..$head_sha" "$out_text"

# Multiple prior markers (claude-review, gemini-review, ai-review) -> round 4.
COMMENTS_JSONL=$(
  review_comment claude-review "$base_sha"
  review_comment gemini-review "$mid_sha"
  review_comment ai-review "$mid_sha"
)
run_collect
expect_contains "collect round 4 across markers" "round=4" "$(cat "$TMP/github-output.txt")"

# Force-pushed (last reviewed SHA is not an ancestor of HEAD) -> falls back to merge-base.
COMMENTS_JSONL=$(review_comment ai-review "$force_sha")
run_collect
expect_contains "collect force-push fallback" "new=$base_sha..$head_sha" "$(cat "$TMP/github-output.txt")"

# Re-reviewing same HEAD -> falls back to merge-base.
COMMENTS_JSONL=$(review_comment ai-review "$head_sha")
run_collect
expect_contains "collect same-HEAD fallback" "new=$base_sha..$head_sha" "$(cat "$TMP/github-output.txt")"
COMMENTS_JSONL=""

# Provider & effort validation.
expect "collect accepts claude + xhigh" "yes" "$(REVIEW_PROVIDER=claude REVIEW_EFFORT=xhigh succeeds run_collect)"
expect_contains "collect outputs claude" "provider=claude" "$(cat "$TMP/github-output.txt")"
expect_contains "collect outputs effort" "effort=xhigh" "$(cat "$TMP/github-output.txt")"

expect "collect rejects unknown provider" "no" "$(REVIEW_PROVIDER=unknown succeeds run_collect)"
expect "collect rejects unknown effort" "no" "$(REVIEW_EFFORT=ultra succeeds run_collect)"

# --- collapse-earlier -------------------------------------------------------
# Arguments: name, the ids that are collapsed, comments.
collapse_earlier() {
  : > "$COLLAPSED"
  COMMENTS_JSONL=$3 bash "$REVIEW_SH" collapse-earlier
  expect "collapse-earlier $1" "$2" "$(paste -sd ' ' "$COLLAPSED")"
}

collapse_earlier "keeps the newest review and other comments" "one two" "$(
  review_comment claude-review "$base_sha" one
  review_comment ai-review "$mid_sha" mallory | jq -c '.author = "mallory"'
  review_comment ai-review "$mid_sha" two
  review_comment ai-review "$mid_sha" quoted | jq -c '.body += "\nMore text"'
  review_comment ai-review "$head_sha" three
)"
collapse_earlier "keeps findings without an inline comment" "two" "$(
  review_comment ai-review "$base_sha" one | jq -c '.body |= "### Important findings outside the diff\n\n- `a.tf:1`\n\n" + .'
  review_comment ai-review "$mid_sha" two
  review_comment ai-review "$head_sha" three
)"
expect "Claude's prompt has the heading that collapse-earlier looks for" yes "$(
  heading=$(sed -n 's/^outside_heading="\(.*\)"$/\1/p' "$REVIEW_SH")
  succeeds grep -F "exact heading \`${heading:?}\`" "$SCRIPT_DIR/../workflows/pull-request.yml"
)"
collapse_earlier "keeps the only review" "" "$(review_comment ai-review "$head_sha" one)"
collapse_earlier "without comments" "" ""

# --- require-review ---------------------------------------------------------
# Arguments: name, whether it succeeds, comments.
require_review() {
  expect "require-review $1" "$2" "$(COMMENTS_JSONL=$3 succeeds bash "$REVIEW_SH" require-review)"
}

require_review "accepts a review of the latest commit" yes "$(review_comment ai-review "$head_sha")"
require_review "accepts the old marker" yes "$(review_comment claude-review "$head_sha")"
require_review "accepts an older review after the latest" yes \
  "$(review_comment ai-review "$head_sha"; review_comment ai-review "$mid_sha")"
require_review "rejects a review of an earlier commit" no "$(review_comment ai-review "$mid_sha")"
require_review "rejects a PR without comments" no ""
require_review "rejects a marker by someone else" no \
  "$(review_comment ai-review "$head_sha" | jq -c '.author = "mallory"')"
require_review "rejects a quoted marker" no \
  "$(review_comment ai-review "$head_sha" | jq -c '.body += "\nMore text"')"

# --- run-gemini -------------------------------------------------------------
run_gemini() {
  GEMINI_API_KEY="${GEMINI_API_KEY-secret}" MODEL=gemini-4-neon-high EFFORT="${EFFORT:-}" \
    RANGE=a..b NEW_RANGE=a..b ROUND=1 RISK_LEVEL=yellow bash "$REVIEW_SH" run-gemini
}

expect "run-gemini rejects missing API key" "no" "$(GEMINI_API_KEY="" succeeds run_gemini)"

run_gemini
args_text=$(cat "$AGY_ARGS")
expect_contains "run-gemini passes settings" "agy-settings.json" "$args_text"
expect_contains "run-gemini passes schema" "review-schema.json" "$args_text"
expect_contains "run-gemini passes model" "gemini-4-neon-high" "$args_text"
expect "run-gemini omits --effort when empty" "no" "$(succeeds grep -qx -- '--effort' "$AGY_ARGS")"

EFFORT=xhigh run_gemini
expect "run-gemini passes --effort when set" "yes" "$(succeeds grep -qx -- '--effort' "$AGY_ARGS")"

err_out=$(AGY_STDOUT='{"error":"quota exceeded"}' AGY_EXIT=1 run_gemini 2>&1 || true)
expect_contains "run-gemini surfaces agy error" "::error::Gemini review failed: quota exceeded" "$err_out"

# --- post (Gemini) ----------------------------------------------------------
run_post() {
  local out="$TMP/post-output.txt"
  : > "$out"
  : > "$INLINE_POSTS"
  : > "$SUMMARY_BODY"
  GITHUB_OUTPUT="$out" bash "$REVIEW_SH" post
}

gemini_output() { # status, risk, reason, inline comments as JSON
  jq -n --arg status "$1" --arg risk "$2" --arg reason "$3" --argjson comments "$4" \
    '{$status, structured_output: {summary: "1 Important finding.", $risk, $reason, inline_comments: $comments}}' \
    > "$RUNNER_TEMP/review-output.json"
}

gemini_output SUCCESS yellow "Touches module logic." '[
  {"path": "./modules/repo/main.tf", "line": 12, "body": "  Missing guard.  "},
  {"path": "main.tf", "line": 5, "body": "**Important:** Already tagged."},
  {"path": "empty.tf", "line": 1, "body": "   "}
]'
PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=2 run_post
expect "post gemini outputs level" "level=yellow" "$(cat "$TMP/post-output.txt")"
expect "post gemini count (skips blank)" "2" "$(wc -l < "$INLINE_POSTS" | tr -d ' ')"
first_inline=$(sed -n '1p' "$INLINE_POSTS")
second_inline=$(sed -n '2p' "$INLINE_POSTS")
expect "post strips leading ./" "modules/repo/main.tf" "$(jq -r '.path' <<< "$first_inline")"
expect "post adds Important prefix" "**Important:** Missing guard." "$(jq -r '.body' <<< "$first_inline")"
expect "post preserves existing prefix" "**Important:** Already tagged." "$(jq -r '.body' <<< "$second_inline")"
summary_text=$(cat "$SUMMARY_BODY")
expect_contains "post gemini heading" "## AI review (Gemini — \`gemini-4-neon-high\`)" "$summary_text"
expect_contains "post gemini risk line" "**Risk according to Gemini: yellow.** Touches module logic." "$summary_text"
expect_contains "post gemini marker" "<!-- ai-review $head_sha -->" "$summary_text"

# Fallback on failed inline comment raises green -> yellow.
gemini_output SUCCESS green "Docs only." '[{"path": "outside.tf", "line": 9, "body": "Broken reference."}]'
FAIL_INLINE=1 PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 run_post
expect "post fallback bumps green to yellow" "level=yellow" "$(cat "$TMP/post-output.txt")"
summary_text=$(cat "$SUMMARY_BODY")
expect_contains "post fallback section" "### Important findings outside the diff" "$summary_text"
expect_contains "post fallback bullet" "- \`outside.tf:9\` — **Important:** Broken reference." "$summary_text"
expect_contains "post fallback reason" "Raised from green to yellow" "$summary_text"

# Fallback when already red keeps red without green-to-yellow message.
gemini_output SUCCESS red "Workflow change." '[{"path": "outside.tf", "line": 9, "body": "**Important:** Broken."}]'
FAIL_INLINE=1 PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 run_post
expect "post fallback keeps red" "level=red" "$(cat "$TMP/post-output.txt")"
expect "post fallback red omits bump text" "no" "$(succeeds grep -Fq 'Raised from green to yellow' "$SUMMARY_BODY")"

# Non-SUCCESS Gemini output fails.
gemini_output ERROR green "Docs only." '[]'
expect "post rejects non-SUCCESS gemini status" "no" \
  "$(PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 succeeds run_post)"

# Malformed findings must fail, not disappear from a green review.
gemini_output SUCCESS green "Docs only." '[{"path": "main.tf", "line": 1}]'
expect "post rejects a finding without a body" "no" \
  "$(PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 succeeds run_post)"

# --- post (Claude) ----------------------------------------------------------
PROVIDER=claude MODEL="" ROUND=3 \
  CLAUDE_OUTPUT='{"summary":"Nothing to fix.","risk":"green","reason":"Docs only."}' \
  run_post
expect "post claude outputs level" "level=green" "$(cat "$TMP/post-output.txt")"
expect "post claude sends no inline calls" "0" "$(wc -l < "$INLINE_POSTS" | tr -d ' ')"
summary_text=$(cat "$SUMMARY_BODY")
expect_contains "post claude heading" "## AI review (Claude)" "$summary_text"
expect_contains "post claude risk line" "**Risk according to Claude: green.** Docs only." "$summary_text"
expect_contains "post claude round and marker" "Round 3, commit $head_sha" "$summary_text"

expect "post rejects unknown risk level" "no" \
  "$(PROVIDER=claude ROUND=1 CLAUDE_OUTPUT='{"summary":"x","risk":"purple","reason":"y"}' succeeds run_post)"
expect "post rejects unknown provider" "no" "$(PROVIDER=other ROUND=1 succeeds run_post)"

exit "$failed"
