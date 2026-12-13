#!/usr/bin/env python3
"""Validate Conventional Commits subjects.

Usage: check_commit_messages.py FILE [FILE ...]
Each line of each file is treated as a commit subject. Exit 1 if any line
fails, so the same checker serves CI and the local commit-msg hook.

Mechanical merge and revert subjects — git's own wording, not authored —
are skipped, matching the PR check's `--no-merges` stance: a `git merge`
or `git revert` commit is not subject to the convention.
"""

import re
import sys

PATTERN = re.compile(
    r"^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)"
    r"(\([a-z0-9._/-]+\))?(!)?: .+"
)
MECHANICAL = re.compile(r"^(Merge|Revert) ")


def main() -> int:
    bad = 0
    for path in sys.argv[1:]:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                subject = line.strip()
                if not subject or subject.startswith("#") \
                        or MECHANICAL.match(subject):
                    continue
                if not PATTERN.match(subject):
                    print(f"bad commit subject: {subject}", file=sys.stderr)
                    print(
                        "expected: type(scope): summary "
                        "(feat|fix|docs|test|ci|chore|...)",
                        file=sys.stderr,
                    )
                    bad += 1
    if bad:
        print(f"{bad} commit subject(s) rejected", file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
