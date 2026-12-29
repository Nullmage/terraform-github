#!/usr/bin/env bash
# Tests review.sh offline with a temporary git repo and fake gh/agy commands.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REVIEW_SH="$SCRIPT_DIR/review.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

gh() {
  case "$*" in
    "api "*"/pulls/"*"/comments --input - --silent")
      local payload path
      payload=$(cat)
      path=$(jq -r '.path' <<< "$payload")
      if [[ -n ${FAIL_INLINE_PATH:-} && $path == "$FAIL_INLINE_PATH" ]]; then
        return 1
      fi
      printf '%s\n' "$payload" >> "$INLINE_POSTS"
      ;;
    "api --paginate "*"/issues/"*"/comments "*) printf '%s' "$COMMENTS_JSONL" ;;
    "api --paginate "*"/pulls/"*"/comments "*) printf '%s' "$INLINE_COMMENTS_JSONL" ;;
    "api "*"/pulls/"*" --jq "*) printf '%s' "$PR_MD" ;;
    "pr comment "*) cat > "$SUMMARY_BODY" ;;
    *) echo "Unexpected call: gh $*" >&2; return 1 ;;
  esac
}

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
export SUMMARY_BODY="$TMP/summary.md"
export AGY_ARGS="$TMP/agy-args.txt"
export PR_MD=$'# Title\n\nBody\n'
export COMMENTS_JSONL=""
export INLINE_COMMENTS_JSONL=""
export FAIL_INLINE_PATH=""
export AGY_STDOUT=""
export AGY_EXIT=0
mkdir -p "$RUNNER_TEMP"

failed=0

expect() { # name, expected, actual
  if [[ $2 == "$3" ]]; then
    echo "ok    $1"
  else
    echo "FAIL  $1: expected '$2', got '$3'"
    failed=1
  fi
}

expect_contains() { # name, needle, haystack
  if grep -Fq -- "$2" <<< "$3"; then
    echo "ok    $1"
  else
    echo "FAIL  $1: expected output to contain '$2'"
    failed=1
  fi
}

# Set up a small git repository with base -> mid -> head plus an unrelated force-push commit.
REPO="$TMP/repo"
git init -q "$REPO"
git_commit() {
  git -C "$REPO" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m "$1"
}
echo "one" > "$REPO/a.txt"
git -C "$REPO" add a.txt
git_commit "base"
base_sha=$(git -C "$REPO" rev-parse HEAD)

echo "two" >> "$REPO/a.txt"
git -C "$REPO" add a.txt
git_commit "mid"
mid_sha=$(git -C "$REPO" rev-parse HEAD)

echo "three" >> "$REPO/a.txt"
git -C "$REPO" add a.txt
git_commit "head"
head_sha=$(git -C "$REPO" rev-parse HEAD)

git -C "$REPO" checkout -q -b alt "$base_sha"
echo "other" >> "$REPO/a.txt"
git -C "$REPO" add a.txt
git_commit "force"
force_sha=$(git -C "$REPO" rev-parse HEAD)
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

run_collect
out_text=$(cat "$TMP/github-output.txt")
expect_contains "collect defaults provider" "provider=gemini" "$out_text"
expect_contains "collect defaults model" "model=gemini-4-neon-high" "$out_text"
expect_contains "collect defaults effort" "effort=" "$out_text"
expect_contains "collect round 1" "round=1" "$out_text"
expect_contains "collect full range" "range=$base_sha..$head_sha" "$out_text"
expect_contains "collect new range on round 1" "new=$base_sha..$head_sha" "$out_text"
expect "collect wrote pr.diff" "yes" "$([[ -s $REPO/review-context/pr.diff ]] && echo yes || echo no)"
expect "collect wrote files.txt" "a.txt" "$(cat "$REPO/review-context/files.txt")"

# Prior review by claude-review marker -> round 2, incremental range.
COMMENTS_JSONL=$(jq -nc --arg sha "$mid_sha" '{author:"github-actions[bot]",body:("Old\n\n<!-- claude-review " + $sha + " -->")}')$'\n'
run_collect
out_text=$(cat "$TMP/github-output.txt")
expect_contains "collect round 2" "round=2" "$out_text"
expect_contains "collect incremental range" "new=$mid_sha..$head_sha" "$out_text"

# Multiple prior markers (claude-review, gemini-review, ai-review) -> round 4.
COMMENTS_JSONL=$(
  jq -nc --arg sha "$base_sha" '{author:"github-actions[bot]",body:("R1\n<!-- claude-review " + $sha + " -->")}'
  jq -nc --arg sha "$mid_sha" '{author:"github-actions[bot]",body:("R2\n<!-- gemini-review " + $sha + " -->")}'
  jq -nc --arg sha "$mid_sha" '{author:"github-actions[bot]",body:("R3\n<!-- ai-review " + $sha + " -->")}'
)$'\n'
run_collect
expect_contains "collect round 4 across markers" "round=4" "$(cat "$TMP/github-output.txt")"

# Force-pushed (last reviewed SHA is not an ancestor of HEAD) -> falls back to merge-base.
COMMENTS_JSONL=$(jq -nc --arg sha "$force_sha" '{author:"github-actions[bot]",body:("Old\n<!-- ai-review " + $sha + " -->")}')$'\n'
run_collect
expect_contains "collect force-push fallback" "new=$base_sha..$head_sha" "$(cat "$TMP/github-output.txt")"

# Re-reviewing same HEAD -> falls back to merge-base.
COMMENTS_JSONL=$(jq -nc --arg sha "$head_sha" '{author:"github-actions[bot]",body:("Same\n<!-- ai-review " + $sha + " -->")}')$'\n'
run_collect
expect_contains "collect same-HEAD fallback" "new=$base_sha..$head_sha" "$(cat "$TMP/github-output.txt")"
COMMENTS_JSONL=""

# Provider & effort validation.
if REVIEW_PROVIDER=claude REVIEW_EFFORT=xhigh run_collect; then ok=yes; else ok=no; fi
expect "collect accepts claude + xhigh" "yes" "$ok"
expect_contains "collect outputs claude" "provider=claude" "$(cat "$TMP/github-output.txt")"
expect_contains "collect outputs effort" "effort=xhigh" "$(cat "$TMP/github-output.txt")"

if REVIEW_PROVIDER=unknown run_collect >/dev/null 2>&1; then accepted=yes; else accepted=no; fi
expect "collect rejects unknown provider" "no" "$accepted"

if REVIEW_EFFORT=ultra run_collect >/dev/null 2>&1; then accepted=yes; else accepted=no; fi
expect "collect rejects unknown effort" "no" "$accepted"

# --- run-gemini -------------------------------------------------------------
if GEMINI_API_KEY="" MODEL=gemini-4-neon-high RANGE=a..b NEW_RANGE=a..b ROUND=1 RISK_LEVEL=green \
  bash "$REVIEW_SH" run-gemini >/dev/null 2>&1; then ok=yes; else ok=no; fi
expect "run-gemini rejects missing API key" "no" "$ok"

AGY_STDOUT='{"status":"SUCCESS"}' AGY_EXIT=0
GEMINI_API_KEY=secret MODEL=gemini-4-neon-high EFFORT="" RANGE=a..b NEW_RANGE=a..b ROUND=1 RISK_LEVEL=yellow \
  bash "$REVIEW_SH" run-gemini
args_text=$(cat "$AGY_ARGS")
expect_contains "run-gemini passes settings" "agy-settings.json" "$args_text"
expect_contains "run-gemini passes schema" "review-schema.json" "$args_text"
expect_contains "run-gemini passes model" "gemini-4-neon-high" "$args_text"
expect "run-gemini omits --effort when empty" "no" "$(grep -qx -- '--effort' "$AGY_ARGS" && echo yes || echo no)"

GEMINI_API_KEY=secret MODEL=gemini-4-neon-high EFFORT=xhigh RANGE=a..b NEW_RANGE=a..b ROUND=1 RISK_LEVEL=yellow \
  bash "$REVIEW_SH" run-gemini
expect "run-gemini passes --effort when set" "yes" "$(grep -qx -- '--effort' "$AGY_ARGS" && echo yes || echo no)"

AGY_STDOUT='{"error":"quota exceeded"}' AGY_EXIT=1
err_out=$(GEMINI_API_KEY=secret MODEL=gemini-4-neon-high EFFORT="" RANGE=a..b NEW_RANGE=a..b ROUND=1 RISK_LEVEL=yellow \
  bash "$REVIEW_SH" run-gemini 2>&1 || true)
expect_contains "run-gemini surfaces agy error" "::error::Gemini review failed: quota exceeded" "$err_out"
AGY_EXIT=0

# --- post (Gemini) ----------------------------------------------------------
run_post() {
  local out="$TMP/post-output.txt"
  : > "$out"
  : > "$INLINE_POSTS"
  : > "$SUMMARY_BODY"
  GITHUB_OUTPUT="$out" bash "$REVIEW_SH" post
}

cat > "$RUNNER_TEMP/review-output.json" <<'EOF'
{
  "status": "SUCCESS",
  "structured_output": {
    "summary": "1 Important finding.",
    "risk": "yellow",
    "reason": "Touches module logic.",
    "inline_comments": [
      {"path": "./modules/repo/main.tf", "line": 12, "body": "  Missing guard.  "},
      {"path": "main.tf", "line": 5, "body": "**Important:** Already tagged."},
      {"path": "empty.tf", "line": 1, "body": "   "}
    ]
  }
}
EOF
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
cat > "$RUNNER_TEMP/review-output.json" <<'EOF'
{
  "status": "SUCCESS",
  "structured_output": {
    "summary": "1 Important finding.",
    "risk": "green",
    "reason": "Docs only.",
    "inline_comments": [
      {"path": "outside.tf", "line": 9, "body": "Broken reference."}
    ]
  }
}
EOF
FAIL_INLINE_PATH="outside.tf" PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 run_post
expect "post fallback bumps green to yellow" "level=yellow" "$(cat "$TMP/post-output.txt")"
summary_text=$(cat "$SUMMARY_BODY")
expect_contains "post fallback section" "### Important findings outside the diff" "$summary_text"
expect_contains "post fallback bullet" "- \`outside.tf:9\` — **Important:** Broken reference." "$summary_text"
expect_contains "post fallback reason" "Raised from green to yellow" "$summary_text"

# Fallback when already red keeps red without green-to-yellow message.
cat > "$RUNNER_TEMP/review-output.json" <<'EOF'
{
  "status": "SUCCESS",
  "structured_output": {
    "summary": "1 Important finding.",
    "risk": "red",
    "reason": "Workflow change.",
    "inline_comments": [
      {"path": "outside.tf", "line": 9, "body": "**Important:** Broken."}
    ]
  }
}
EOF
FAIL_INLINE_PATH="outside.tf" PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 run_post
expect "post fallback keeps red" "level=red" "$(cat "$TMP/post-output.txt")"
expect "post fallback red omits bump text" "no" "$(grep -Fq 'Raised from green to yellow' "$SUMMARY_BODY" && echo yes || echo no)"
FAIL_INLINE_PATH=""

# Non-SUCCESS Gemini output fails.
echo '{"status":"ERROR","structured_output":{"summary":"x","risk":"green","reason":"y","inline_comments":[]}}' \
  > "$RUNNER_TEMP/review-output.json"
if PROVIDER=gemini MODEL=gemini-4-neon-high ROUND=1 run_post >/dev/null 2>&1; then ok=yes; else ok=no; fi
expect "post rejects non-SUCCESS gemini status" "no" "$ok"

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

if PROVIDER=claude ROUND=1 CLAUDE_OUTPUT='{"summary":"x","risk":"purple","reason":"y"}' \
  run_post >/dev/null 2>&1; then ok=yes; else ok=no; fi
expect "post rejects unknown risk level" "no" "$ok"

if PROVIDER=other ROUND=1 run_post >/dev/null 2>&1; then ok=yes; else ok=no; fi
expect "post rejects unknown provider" "no" "$ok"

exit "$failed"
