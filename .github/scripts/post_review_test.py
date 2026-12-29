#!/usr/bin/env python3
"""Offline unit tests for post_review.py (never contacts GitHub)."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import post_review  # noqa: E402

SAMPLE_DIFF = """diff --git a/main.tf b/main.tf
index 1111111..2222222 100644
--- a/main.tf
+++ b/main.tf
@@ -10,1 +10,4 @@
 context 10
+++ fake header line inside hunk
+line 12
+line 13
@@ -30,1 +33,1 @@
-old 30
+line 33
@@ -39,4 +42,2 @@
 context 42
-deleted 40
-deleted 41
 context 43
diff --git a/deleted.tf b/deleted.tf
deleted file mode 100644
--- a/deleted.tf
+++ /dev/null
@@ -1,3 +0,0 @@
-gone
-gone 2
-gone 3
diff --git a/dir/spaced file.tf b/dir/spaced file.tf
new file mode 100644
--- /dev/null
+++ "b/dir/spaced file.tf"
@@ -0,0 +1,2 @@
+a
+b
diff --git a/café.tf b/café.tf
new file mode 100644
--- /dev/null
+++ "b/caf\\303\\251.tf"
@@ -0,0 +1,1 @@
+ok
"""


class ParseDiffLinesTests(unittest.TestCase):
    def test_parses_context_additions_deletions_tricky_lines_and_utf8_paths(self) -> None:
        lines = post_review.parse_diff_lines(SAMPLE_DIFF)
        # Hunk 1: context 10, added 11 (+++ fake header), 12, 13
        # Hunk 2: modified 33
        # Hunk 3 (pure deletion with unified context): context 42, 43
        self.assertEqual(lines["main.tf"], {10, 11, 12, 13, 33, 42, 43})
        self.assertNotIn("fake header line inside hunk", lines)
        self.assertNotIn("deleted.tf", lines)
        self.assertEqual(lines["dir/spaced file.tf"], {1, 2})
        self.assertEqual(lines["café.tf"], {1})


class ExtractReviewPayloadTests(unittest.TestCase):
    def test_extracts_agy_envelope_and_normalizes_comments(self) -> None:
        raw = {
            "status": "SUCCESS",
            "structured_output": {
                "summary": "1 Important finding.",
                "risk": "red",
                "reason": "Touches workflow permissions.",
                "inline_comments": [
                    {
                        "path": "./main.tf",
                        "line": 12,
                        "body": "Missing validation on input.",
                    },
                    {
                        "path": "main.tf",
                        "line": 12,
                        "body": "**Important:** Missing validation on input.",
                    },
                    {
                        "path": "main.tf",
                        "line": 33,
                        "body": "   ",
                    },
                ],
            },
        }
        payload = post_review.extract_review_payload(raw)
        self.assertEqual(payload["risk"], "red")
        self.assertEqual(len(payload["inline_comments"]), 1)
        self.assertEqual(
            payload["inline_comments"][0],
            {
                "path": "main.tf",
                "line": 12,
                "body": "**Important:** Missing validation on input.",
            },
        )

    def test_falls_back_to_response_json_when_structured_output_absent(self) -> None:
        raw = {
            "status": "SUCCESS",
            "response": json.dumps(
                {
                    "summary": "Nothing to fix.",
                    "risk": "green",
                    "reason": "Docs only.",
                    "inline_comments": [],
                }
            ),
        }
        payload = post_review.extract_review_payload(raw)
        self.assertEqual(payload["risk"], "green")
        self.assertEqual(payload["inline_comments"], [])

    def test_rejects_error_status(self) -> None:
        with self.assertRaises(ValueError):
            post_review.extract_review_payload({"status": "ERROR", "error": "bad model"})

    def test_rejects_unknown_risk_level(self) -> None:
        raw = {
            "status": "SUCCESS",
            "structured_output": {
                "summary": "x",
                "risk": "purple",
                "reason": "y",
                "inline_comments": [],
            },
        }
        with self.assertRaises(ValueError):
            post_review.extract_review_payload(raw)

    def test_rejects_invalid_inline_comment_line(self) -> None:
        raw = {
            "status": "SUCCESS",
            "structured_output": {
                "summary": "x",
                "risk": "yellow",
                "reason": "y",
                "inline_comments": [{"path": "main.tf", "line": True, "body": "oops"}],
            },
        }
        with self.assertRaises(ValueError):
            post_review.extract_review_payload(raw)


class PostReviewTests(unittest.TestCase):
    def test_posts_valid_inline_including_context_and_falls_back_for_out_of_diff_and_422(
        self,
    ) -> None:
        calls: list[tuple[list[str], str | None]] = []

        def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
            stdin_data = kwargs.get("input")
            calls.append((cmd, stdin_data if isinstance(stdin_data, str) else None))
            if cmd[0] == "git" and "diff" in cmd:
                return subprocess.CompletedProcess(cmd, 0, stdout=SAMPLE_DIFF, stderr="")
            if cmd[:3] == ["gh", "api", "-X"] and stdin_data:
                body = json.loads(stdin_data)
                if body["line"] == 33:
                    return subprocess.CompletedProcess(cmd, 1, stdout="", stderr="HTTP 422")
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
            if cmd[:3] == ["gh", "pr", "comment"]:
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
            raise AssertionError(f"Unexpected command: {cmd}")

        raw = {
            "status": "SUCCESS",
            "structured_output": {
                "summary": "4 Important findings.",
                "risk": "yellow",
                "reason": "Changes module logic.",
                "inline_comments": [
                    {"path": "main.tf", "line": 12, "body": "**Important:** In-diff finding."},
                    {
                        "path": "main.tf",
                        "line": 42,
                        "body": "**Important:** Context line around deletion.",
                    },
                    {"path": "main.tf", "line": 33, "body": "**Important:** Triggers 422."},
                    {"path": "main.tf", "line": 99, "body": "**Important:** Outside diff."},
                ],
            },
        }

        with tempfile.TemporaryDirectory() as tmp:
            gh_output = os.path.join(tmp, "github_output")
            level = post_review.post_review(
                raw_data=raw,
                repo="example/repo",
                pr="42",
                head_sha="a" * 40,
                rev_range="base..head",
                round_num="2",
                provider="Gemini",
                model="gemini-4-neon-high",
                github_output=gh_output,
                runner=fake_run,
            )
            self.assertEqual(level, "yellow")
            self.assertEqual(Path(gh_output).read_text(encoding="utf-8"), "level=yellow\n")

        # 1 git diff + 3 inline attempts (lines 12, 42, 33; 99 skipped pre-API) + 1 pr comment
        self.assertEqual(len(calls), 5)
        self.assertIn("--unified=3", calls[0][0])
        self.assertIn("core.quotePath=false", calls[0][0])

        inline_12 = json.loads(calls[1][1] or "{}")
        self.assertEqual(inline_12["line"], 12)
        inline_42 = json.loads(calls[2][1] or "{}")
        self.assertEqual(inline_42["line"], 42)
        self.assertEqual(inline_42["side"], "RIGHT")

        summary_body = calls[4][1] or ""
        self.assertIn("## AI review (Gemini — `gemini-4-neon-high`)", summary_body)
        self.assertIn("### Important findings outside the diff", summary_body)
        self.assertIn("`main.tf:33`", summary_body)
        self.assertIn("`main.tf:99`", summary_body)
        self.assertNotIn("`main.tf:12`", summary_body)
        self.assertNotIn("`main.tf:42`", summary_body)
        self.assertIn("**Risk according to Gemini: yellow.** Changes module logic.", summary_body)
        self.assertIn("Round 2, commit " + "a" * 40, summary_body)
        self.assertIn("<!-- ai-review " + "a" * 40 + " -->", summary_body)

    def test_raises_green_to_yellow_when_important_finding_falls_back(self) -> None:
        calls: list[tuple[list[str], str | None]] = []

        def fake_run(cmd: list[str], **kwargs: object) -> subprocess.CompletedProcess[str]:
            stdin_data = kwargs.get("input")
            calls.append((cmd, stdin_data if isinstance(stdin_data, str) else None))
            if cmd[0] == "git" and "diff" in cmd:
                return subprocess.CompletedProcess(cmd, 0, stdout=SAMPLE_DIFF, stderr="")
            if cmd[:3] == ["gh", "pr", "comment"]:
                return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")
            raise AssertionError(f"Unexpected command: {cmd}")

        raw = {
            "status": "SUCCESS",
            "structured_output": {
                "summary": "1 Important finding.",
                "risk": "green",
                "reason": "Small docs change.",
                "inline_comments": [
                    {"path": "README.md", "line": 500, "body": "**Important:** Wrong example."}
                ],
            },
        }

        with tempfile.TemporaryDirectory() as tmp:
            gh_output = os.path.join(tmp, "github_output")
            level = post_review.post_review(
                raw_data=raw,
                repo="example/repo",
                pr="7",
                head_sha="b" * 40,
                rev_range="base..head",
                round_num="1",
                github_output=gh_output,
                runner=fake_run,
            )
            self.assertEqual(level, "yellow")
            self.assertEqual(Path(gh_output).read_text(encoding="utf-8"), "level=yellow\n")

        summary_body = calls[1][1] or ""
        self.assertIn("**Risk according to Gemini: yellow.**", summary_body)
        self.assertIn("Raised from green to yellow", summary_body)

    def test_rejects_flag_like_git_range(self) -> None:
        with self.assertRaises(ValueError):
            post_review.get_diff_lines("--output=/tmp/pwned")


if __name__ == "__main__":
    unittest.main()
