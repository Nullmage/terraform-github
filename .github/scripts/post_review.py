#!/usr/bin/env python3
"""Post an AI pull request review (inline comments + summary) via gh.

Keeps GH_TOKEN isolated from the model invocation step: the AI review writes
structured JSON to a file, and this script validates it, checks line numbers
against the PR diff, posts resolvable inline comments, and posts the summary.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

VALID_RISKS = frozenset({"green", "yellow", "red"})
HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
IMPORTANT_PREFIX_RE = re.compile(r"^\*\*Important:?\*\*:?\s*", re.IGNORECASE)
SIMPLE_ESCAPES = {
    "a": b"\a",
    "b": b"\b",
    "f": b"\f",
    "n": b"\n",
    "r": b"\r",
    "t": b"\t",
    "v": b"\v",
    "\\": b"\\",
    '"': b'"',
}


def unquote_git_path(raw: str) -> str:
    """Decode a git diff path (stripping b/ prefix and C-style UTF-8 escapes)."""
    path = raw.rstrip("\r\n")
    if len(path) >= 2 and path[0] == '"' and path[-1] == '"':
        inner = path[1:-1]
        buf = bytearray()
        i = 0
        n = len(inner)
        while i < n:
            ch = inner[i]
            if ch == "\\" and i + 1 < n:
                nxt = inner[i + 1]
                if nxt in SIMPLE_ESCAPES:
                    buf.extend(SIMPLE_ESCAPES[nxt])
                    i += 2
                    continue
                if i + 3 < n and all(c in "01234567" for c in inner[i + 1 : i + 4]):
                    buf.append(int(inner[i + 1 : i + 4], 8))
                    i += 4
                    continue
            buf.extend(ch.encode("utf-8"))
            i += 1
        path = buf.decode("utf-8", errors="surrogateescape")
    if path.startswith("b/"):
        path = path[2:]
    return path


def parse_diff_lines(diff_text: str) -> dict[str, set[int]]:
    """Return {path: set_of_right_side_line_numbers} from a unified git diff."""
    valid: dict[str, set[int]] = {}
    current_path: str | None = None
    expect_new_file = False
    in_hunk = False
    old_rem = 0
    new_rem = 0
    new_line = 0

    for line in diff_text.splitlines():
        if in_hunk:
            if line.startswith(" "):
                if current_path is not None:
                    valid[current_path].add(new_line)
                new_line += 1
                old_rem -= 1
                new_rem -= 1
            elif line.startswith("+"):
                if current_path is not None:
                    valid[current_path].add(new_line)
                new_line += 1
                new_rem -= 1
            elif line.startswith("-"):
                old_rem -= 1
            elif line.startswith("\\"):
                pass
            else:
                in_hunk = False

            if in_hunk and old_rem <= 0 and new_rem <= 0:
                in_hunk = False
            if in_hunk or line.startswith((" ", "+", "-", "\\")):
                continue

        if line.startswith("diff --git "):
            current_path = None
            expect_new_file = False
        elif line.startswith("--- "):
            expect_new_file = True
        elif expect_new_file and line.startswith("+++ "):
            expect_new_file = False
            target = line[4:].strip()
            if target == "/dev/null":
                current_path = None
            else:
                current_path = unquote_git_path(target)
                valid.setdefault(current_path, set())
        elif current_path is not None and line.startswith("@@ "):
            match = HUNK_RE.match(line)
            if not match:
                continue
            old_rem = int(match.group(2)) if match.group(2) is not None else 1
            new_line = int(match.group(3))
            new_rem = int(match.group(4)) if match.group(4) is not None else 1
            in_hunk = old_rem > 0 or new_rem > 0

    return valid


def normalize_path(path: str) -> str:
    """Normalize a repo-relative path reported by the AI review."""
    cleaned = path.strip().replace("\\", "/")
    while cleaned.startswith("./"):
        cleaned = cleaned[2:]
    if cleaned.startswith("b/") and not Path(cleaned).exists():
        cleaned = cleaned[2:]
    return cleaned


def normalize_important_body(body: str) -> str:
    """Ensure every inline comment starts with '**Important:** '."""
    stripped = body.strip()
    if not stripped:
        return ""
    if IMPORTANT_PREFIX_RE.match(stripped):
        rest = IMPORTANT_PREFIX_RE.sub("", stripped, count=1).lstrip()
        return f"**Important:** {rest}" if rest else "**Important:**"
    return f"**Important:** {stripped}"


def extract_review_payload(raw_data: Any) -> dict[str, Any]:
    """Extract and validate {summary, risk, reason, inline_comments} from agy JSON."""
    if not isinstance(raw_data, dict):
        raise ValueError("Review output must be a JSON object")

    if "status" in raw_data:
        status = raw_data.get("status")
        if status != "SUCCESS":
            error = raw_data.get("error") or f"review status was {status!r}"
            raise ValueError(f"AI review run failed: {error}")

    if "structured_output" in raw_data and raw_data["structured_output"] is not None:
        payload = raw_data["structured_output"]
    elif "risk" in raw_data and "summary" in raw_data:
        payload = raw_data
    elif isinstance(raw_data.get("response"), str) and raw_data["response"].strip():
        try:
            payload = json.loads(raw_data["response"])
        except json.JSONDecodeError as exc:
            raise ValueError(
                f"Review output lacked structured_output and response was not JSON: {exc}"
            ) from exc
    else:
        raise ValueError("Review output is missing structured_output")

    if not isinstance(payload, dict):
        raise ValueError("structured_output must be a JSON object")

    risk = payload.get("risk")
    if risk not in VALID_RISKS:
        raise ValueError(f"Invalid risk level: {risk!r} (expected green, yellow, or red)")

    summary = payload.get("summary")
    if not isinstance(summary, str) or not summary.strip():
        raise ValueError("summary must be a non-empty string")

    reason = payload.get("reason")
    if not isinstance(reason, str) or not reason.strip():
        raise ValueError("reason must be a non-empty string")

    raw_comments = payload.get("inline_comments", [])
    if not isinstance(raw_comments, list):
        raise ValueError("inline_comments must be a list")

    comments: list[dict[str, Any]] = []
    seen: set[tuple[str, int, str]] = set()
    for idx, item in enumerate(raw_comments):
        if not isinstance(item, dict):
            raise ValueError(f"inline_comments[{idx}] must be an object")
        path = item.get("path")
        line = item.get("line")
        body = item.get("body")
        if not isinstance(path, str) or not path.strip():
            raise ValueError(f"inline_comments[{idx}].path must be a non-empty string")
        if isinstance(line, bool) or not isinstance(line, int) or line < 1:
            raise ValueError(f"inline_comments[{idx}].line must be a positive integer")
        if not isinstance(body, str):
            raise ValueError(f"inline_comments[{idx}].body must be a string")

        norm_path = normalize_path(path)
        norm_body = normalize_important_body(body)
        if not norm_body:
            continue
        key = (norm_path, line, norm_body)
        if key in seen:
            continue
        seen.add(key)
        comments.append({"path": norm_path, "line": line, "body": norm_body})

    return {
        "summary": summary.strip(),
        "risk": risk,
        "reason": reason.strip(),
        "inline_comments": comments,
    }


def get_diff_lines(rev_range: str, runner: Any = subprocess.run) -> dict[str, set[int]]:
    """Run git diff --unified=3 on rev_range and return valid right-side lines."""
    if not rev_range or rev_range.startswith("-"):
        raise ValueError(f"Invalid git revision range: {rev_range!r}")
    proc = runner(
        ["git", "-c", "core.quotePath=false", "diff", "--unified=3", "--no-ext-diff", rev_range],
        check=True,
        capture_output=True,
        text=True,
    )
    return parse_diff_lines(proc.stdout)


def post_inline_comment(
    repo: str,
    pr: str,
    head_sha: str,
    path: str,
    line: int,
    body: str,
    runner: Any = subprocess.run,
) -> tuple[bool, str]:
    """Post a single inline PR review comment via gh api JSON stdin."""
    request_body = json.dumps(
        {
            "body": body,
            "commit_id": head_sha,
            "path": path,
            "line": line,
            "side": "RIGHT",
        }
    )
    proc = runner(
        [
            "gh",
            "api",
            "-X",
            "POST",
            f"repos/{repo}/pulls/{pr}/comments",
            "--input",
            "-",
            "--silent",
        ],
        input=request_body,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode == 0:
        return True, ""
    return False, (proc.stderr or proc.stdout or f"exit {proc.returncode}").strip()


def format_summary_comment(
    *,
    provider: str,
    model: str,
    summary: str,
    risk: str,
    reason: str,
    round_num: str,
    head_sha: str,
    fallback_findings: list[dict[str, Any]],
) -> str:
    """Format the top-level PR summary comment with the ai-review HTML marker."""
    heading = f"## AI review ({provider} — `{model}`)" if model else f"## AI review ({provider})"
    sections = [heading, summary]

    if fallback_findings:
        lines = [
            "### Important findings outside the diff",
            "",
            "These could not be attached to a diff line automatically:",
            "",
        ]
        for finding in fallback_findings:
            lines.append(f"- `{finding['path']}:{finding['line']}` — {finding['body']}")
        sections.append("\n".join(lines))

    sections.append(f"**Risk according to {provider}: {risk}.** {reason}")
    sections.append(f"Round {round_num}, commit {head_sha}")
    sections.append(f"<!-- ai-review {head_sha} -->")
    return "\n\n".join(sections) + "\n"


def post_review(
    *,
    raw_data: Any,
    repo: str,
    pr: str,
    head_sha: str,
    rev_range: str,
    round_num: str,
    provider: str = "Gemini",
    model: str = "",
    github_output: str | None = None,
    runner: Any = subprocess.run,
) -> str:
    """Validate review output, post inline comments + summary, and emit risk level."""
    payload = extract_review_payload(raw_data)
    diff_lines = get_diff_lines(rev_range, runner=runner)

    fallback_findings: list[dict[str, Any]] = []
    for comment in payload["inline_comments"]:
        path = comment["path"]
        line = comment["line"]
        if line in diff_lines.get(path, set()):
            ok, err = post_inline_comment(
                repo=repo,
                pr=pr,
                head_sha=head_sha,
                path=path,
                line=line,
                body=comment["body"],
                runner=runner,
            )
            if not ok:
                print(
                    f"::warning::Inline comment on {path}:{line} failed ({err}); "
                    "including it in the summary comment instead.",
                    file=sys.stderr,
                )
                fallback_findings.append(comment)
        else:
            fallback_findings.append(comment)

    effective_risk = payload["risk"]
    reason = payload["reason"]
    if fallback_findings and effective_risk == "green":
        effective_risk = "yellow"
        reason = (
            f"{reason} Raised from green to yellow because Important findings "
            "could not be attached as blocking inline threads."
        )

    comment_body = format_summary_comment(
        provider=provider,
        model=model,
        summary=payload["summary"],
        risk=effective_risk,
        reason=reason,
        round_num=round_num,
        head_sha=head_sha,
        fallback_findings=fallback_findings,
    )

    runner(
        ["gh", "pr", "comment", str(pr), "--repo", repo, "--body-file", "-"],
        input=comment_body,
        check=True,
        text=True,
    )

    if github_output:
        with open(github_output, "a", encoding="utf-8") as fh:
            fh.write(f"level={effective_risk}\n")

    return effective_risk


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(f"Usage: {argv[0]} <review-output.json>", file=sys.stderr)
        return 2

    raw_text = Path(argv[1]).read_text(encoding="utf-8")
    raw_data = json.loads(raw_text)

    required_env = ["GITHUB_REPOSITORY", "PR", "HEAD_SHA", "RANGE", "ROUND"]
    missing = [name for name in required_env if not os.environ.get(name)]
    if missing:
        print(f"Missing required environment variables: {', '.join(missing)}", file=sys.stderr)
        return 2

    post_review(
        raw_data=raw_data,
        repo=os.environ["GITHUB_REPOSITORY"],
        pr=os.environ["PR"],
        head_sha=os.environ["HEAD_SHA"],
        rev_range=os.environ["RANGE"],
        round_num=os.environ["ROUND"],
        provider=os.environ.get("PROVIDER", "Gemini"),
        model=os.environ.get("MODEL", ""),
        github_output=os.environ.get("GITHUB_OUTPUT"),
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
