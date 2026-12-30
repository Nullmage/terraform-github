#!/usr/bin/env bash
# Helpers for the automated PR review job in pull-request.yml.
#
#   review.sh collect-context  validate review vars, fetch PR context and diffs
#   review.sh install-agy      download and verify the pinned Antigravity CLI
#   review.sh run-gemini       run Gemini review via agy (no GH_TOKEN)
#   review.sh post             validate output and post inline/summary comments
#   review.sh collapse-earlier collapse the summaries of earlier reviews as outdated
#   review.sh require-review   fail unless the PR's latest commit has an AI review
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
review_dir="$(cd "$script_dir/../review" && pwd)"

# Pinned from https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json
AGY_URL="https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.4-4620199824064512/linux-x64/cli_linux_x64.tar.gz"
AGY_SHA512="ec5844c3130cd78b9ccdb10ec9bf6f6ec960933b4cc3efe7c23c6a80b4635591d2a4b3cc9d8e25c5afe0b60adddca3452cbea67112bade42f09240ad5e1d3272"

# Findings below it have no inline comment, so the summary is the only place that shows them.
# Claude's prompt in pull-request.yml has the same heading.
outside_heading="### Important findings outside the diff"

# Reads comments as JSON lines, and prints those that are the summary of an AI review, with the
# commit that it covered as sha. The summaries end with it.
review_summaries() {
  jq -c 'select(.author == "github-actions[bot]")
    | . + (.body | capture("<!-- (?:ai|claude|gemini)-review (?<sha>[0-9a-f]{40}) -->\\s*\\z"))'
}

reviewed_commits() {
  review_summaries | jq -r '.sha'
}

collect_context() {
  local provider="${REVIEW_PROVIDER:-gemini}"
  if [[ $provider != gemini && $provider != claude ]]; then
    echo "::error::Unknown REVIEW_PROVIDER '$provider' (expected 'gemini' or 'claude')"
    exit 1
  fi

  local model="${REVIEW_MODEL:-gemini-4-neon-high}"
  local effort="${REVIEW_EFFORT:-}"
  if [[ -n $effort && ! $effort =~ ^(low|medium|high|xhigh|max)$ ]]; then
    echo "::error::Unknown REVIEW_EFFORT '$effort' (expected low, medium, high, xhigh, or max)"
    exit 1
  fi

  mkdir -p review-context
  local trusted='select(.user.login == "github-actions[bot]" or (.author_association | IN("OWNER", "MEMBER", "COLLABORATOR")))'
  local api="repos/$GITHUB_REPOSITORY"
  gh api "$api/pulls/$PR" --jq '"# \(.title)\n\n\(.body // "")"' > review-context/pull-request.md
  gh api --paginate "$api/issues/$PR/comments" \
    --jq ".[] | $trusted | {author: .user.login, body}" > review-context/comments.jsonl
  gh api --paginate "$api/pulls/$PR/comments" \
    --jq ".[] | $trusted | {id, in_reply_to_id, author: .user.login, path, line, body}" \
    > review-context/inline-comments.jsonl

  local reviewed last round from new
  reviewed=$(reviewed_commits < review-context/comments.jsonl)
  last=$(tail -n 1 <<< "$reviewed")
  round=$(($(grep -c . <<< "$reviewed" || true) + 1))

  # After a force push, the last reviewed commit may not be part of the PR any more.
  from=$(git merge-base "$BASE_SHA" "$HEAD_SHA")
  if [[ -n $last && $last != "$HEAD_SHA" ]] && git merge-base --is-ancestor "$last" "$HEAD_SHA"; then
    new="$last..$HEAD_SHA"
  else
    new="$from..$HEAD_SHA"
  fi
  git diff --no-ext-diff "$from..$HEAD_SHA" > review-context/pr.diff
  git diff --no-ext-diff "$new" > review-context/new.diff
  git log --oneline "$from..$HEAD_SHA" > review-context/commits.txt
  git ls-files > review-context/files.txt

  # Claude posts its inline comments itself, so it doesn't return them.
  local claude_schema
  claude_schema=$(jq -c 'del(.properties.inline_comments) | .required -= ["inline_comments"]' \
    "$review_dir/review-schema.json")

  {
    echo "provider=$provider"
    echo "model=$model"
    echo "effort=$effort"
    echo "range=$from..$HEAD_SHA"
    echo "new=$new"
    echo "round=$round"
    echo "claude_schema=$claude_schema"
  } >> "$GITHUB_OUTPUT"
}

install_agy() {
  local archive="$RUNNER_TEMP/agy.tar.gz"
  local bin_dir="$RUNNER_TEMP/bin"
  mkdir -p "$bin_dir"
  curl -fsSL -o "$archive" "$AGY_URL"
  printf '%s  %s\n' "$AGY_SHA512" "$archive" | sha512sum -c -
  tar -xzf "$archive" -C "$RUNNER_TEMP" antigravity
  mv "$RUNNER_TEMP/antigravity" "$bin_dir/agy"
  chmod +x "$bin_dir/agy"
  echo "$bin_dir" >> "$GITHUB_PATH"
}

run_gemini() {
  if [[ -z "${GEMINI_API_KEY:-}" ]]; then
    echo "::error::GEMINI_API_KEY secret is not set"
    exit 1
  fi

  local prompt
  # shellcheck disable=SC2153 # ROUND comes from the workflow
  prompt=$(cat <<EOF
Review pull request #${PR} of ${GITHUB_REPOSITORY} by following \`REVIEW.md\`.

- Whole PR diff: \`review-context/pr.diff\` (\`${RANGE}\`)
- Unreviewed diff: \`review-context/new.diff\` (\`${NEW_RANGE}\`)
- Commits: \`review-context/commits.txt\` | Files: \`review-context/files.txt\`
- Title & description: \`review-context/pull-request.md\`
- Earlier comments: \`review-context/comments.jsonl\` and \`review-context/inline-comments.jsonl\`
- Review round: ${ROUND} | Risk level so far: ${RISK_LEVEL}

You have read-only \`read_file\` access and no shell commands. Put Important findings in
\`inline_comments\` (repo-relative \`path\`, 1-based \`line\` in the new file, \`body\`
starting with \`**Important:**\`), or \`[]\` if none.
EOF
  )

  # shellcheck disable=SC2153 # MODEL comes from the workflow
  local args=(
    --no-server --disable-slash-commands --print-timeout 15m
    --settings "$review_dir/agy-settings.json"
    --model "$MODEL" --output-format json
    --json-schema "$review_dir/review-schema.json"
  )
  if [[ -n "${EFFORT:-}" ]]; then args+=(--effort "$EFFORT"); fi

  if ! agy "${args[@]}" -p "$prompt" > "$RUNNER_TEMP/review-output.json"; then
    local err
    err=$(jq -r '.error // empty' "$RUNNER_TEMP/review-output.json" 2>/dev/null || true)
    if [[ -n "$err" ]]; then echo "::error::Gemini review failed: $err"; fi
    exit 1
  fi
}

post_review() {
  local payload label model=""
  case "${PROVIDER:-}" in
    gemini)
      local out="$RUNNER_TEMP/review-output.json"
      jq -e '.status == "SUCCESS" and (.structured_output | type == "object")' "$out" > /dev/null
      payload=$(jq -c '.structured_output' "$out")
      label="Gemini"
      model=" — \`$MODEL\`"
      ;;
    claude)
      payload="${CLAUDE_OUTPUT:-}"
      label="Claude"
      ;;
    *)
      echo "::error::Unknown PROVIDER '${PROVIDER:-}'"
      exit 1
      ;;
  esac

  local risk summary reason
  risk=$(jq -er '.risk | select(IN("green", "yellow", "red"))' <<< "$payload")
  summary=$(jq -er '.summary' <<< "$payload")
  reason=$(jq -er '.reason' <<< "$payload")

  # Each item becomes the body of an API request. Not piped into the loop, so that an error
  # in jq stops the script instead of losing findings.
  local items item fallback=""
  items=$(jq -c --arg sha "$HEAD_SHA" '.inline_comments // [] | .[]
    | .path |= sub("^(\\./)+"; "")
    | .body |= gsub("^\\s+|\\s+$"; "")
    | select(.body != "")
    | .body |= if test("^\\*\\*Important:?\\*\\*") then . else "**Important:** " + . end
    | {commit_id: $sha, side: "RIGHT", path, line, body}' <<< "$payload")
  while IFS= read -r item; do
    [[ -n $item ]] || continue
    if ! gh api -X POST "repos/$GITHUB_REPOSITORY/pulls/$PR/comments" --input - --silent <<< "$item"; then
      fallback+=$'\n'$(jq -r '"- `\(.path):\(.line)` — \(.body)"' <<< "$item")
    fi
  done <<< "$items"

  if [[ -n $fallback ]]; then
    summary+=$'\n\n'"$outside_heading"$'\n'"$fallback"
    if [[ $risk == green ]]; then
      risk=yellow
      reason+=" Raised from green to yellow because an Important finding could not be posted inline."
    fi
  fi

  printf '## AI review (%s)\n\n%s\n\n**Risk according to %s: %s.** %s\n\nRound %s, commit %s\n\n<!-- ai-review %s -->\n' \
    "$label$model" "$summary" "$label" "$risk" "$reason" "$ROUND" "$HEAD_SHA" "$HEAD_SHA" \
    | gh pr comment "$PR" --repo "$GITHUB_REPOSITORY" --body-file -
  echo "level=$risk" >> "$GITHUB_OUTPUT"
}

# Only hides them: later rounds still read them.
collapse_earlier() {
  local comments ids id
  comments=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$PR/comments" \
    --jq '.[] | {id: .node_id, author: .user.login, body}')
  # All but the newest, and those with findings that aren't shown anywhere else.
  ids=$(review_summaries <<< "$comments" | jq -rs --arg heading "$outside_heading" \
    '.[:-1][] | select(.body | contains($heading) | not) | .id')
  for id in $ids; do
    # shellcheck disable=SC2016 # $id is a GraphQL variable
    gh api graphql --silent -f id="$id" -f query='mutation($id: ID!) {
      minimizeComment(input: {subjectId: $id, classifier: OUTDATED}) { clientMutationId }
    }'
  done
}

require_review() {
  local comments reviewed
  comments=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$PR/comments" \
    --jq '.[] | {author: .user.login, body}')
  reviewed=$(reviewed_commits <<< "$comments")
  if ! grep -qx "$HEAD_SHA" <<< "$reviewed"; then
    echo "::error::No AI review of $HEAD_SHA yet. Add the label 'ai-review' to start one."
    exit 1
  fi
}

case "${1:-}" in
  collect-context) collect_context ;;
  install-agy) install_agy ;;
  run-gemini) run_gemini ;;
  post) post_review ;;
  collapse-earlier) collapse_earlier ;;
  require-review) require_review ;;
  *) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
