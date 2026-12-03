#!/usr/bin/env python3
"""Checks the numbering, labels, and citations in the agent rule files.

The rules are in the References section of skel/AGENTS.md. A citation such as
`GIT#40.signing` must keep pointing at the same clause, so every header needs
its section number, every bullet needs a label that is unique in its section,
and every citation in the rule files must resolve.

Usage: agent-rules.test.py [repo]   (repo defaults to this script's repository)
"""
import re
import sys
from pathlib import Path

repo = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent)
agents = repo / "skel/.config/agents"
rule_files = sorted(p for p in agents.glob("*.md") if p.name != "AGENTS-TEMPLATE.md")
cite_files = [repo / "skel/AGENTS.md", *sorted(agents.glob("*.md"))]

problems = []
targets = set()

for path in rule_files:
    base = path.stem
    section = None
    parent = None
    labels = set()
    fenced = False
    for n, line in enumerate(path.read_text().splitlines(), 1):
        where = f"{path.relative_to(repo)}:{n}"
        if line.lstrip().startswith("```"):
            fenced = not fenced
        if fenced:
            continue
        if m := re.match(r"(#+) ", line):
            depth = len(m[1])
            if depth == 1:
                continue
            if depth > 3:
                problems.append(f"{where}: headers deeper than ### are not allowed")
                continue
            if depth == 2 and (h := re.match(r"## ([1-9]\d*0) ", line)):
                section = parent = h[1]
            elif depth == 3 and (h := re.match(r"### ([1-9]\d*0)\.([1-9]\d*0) ", line)) and h[1] == parent:
                section = f"{h[1]}.{h[2]}"
            else:
                problems.append(f"{where}: header lacks a valid section number: {line}")
                continue
            if f"{base}#{section}" in targets:
                problems.append(f"{where}: section number {section} is used twice")
            targets.add(f"{base}#{section}")
            labels = set()
        elif re.match(r"\s+([-*+]|\d+\.)\s", line):
            problems.append(f"{where}: nested bullets are not allowed")
        elif re.match(r"([-*+]|\d+\.)\s", line):
            if not (b := re.match(r"- \[([a-z][a-z0-9-]*)\] ", line)):
                problems.append(f"{where}: bullet lacks a label such as '- [name] ': {line[:60]}")
            elif section is None:
                problems.append(f"{where}: bullet [{b[1]}] is outside any numbered section")
            elif b[1] in labels:
                problems.append(f"{where}: label [{b[1]}] is used twice in section {section}")
            else:
                labels.add(b[1])
                targets.add(f"{base}#{section}.{b[1]}")

bases = "|".join(p.stem for p in rule_files)
for path in cite_files:
    for n, line in enumerate(path.read_text().splitlines(), 1):
        for m in re.finditer(rf"(?<![\w<])(?:{bases})#[\w.-]*", line):
            cite = m[0].rstrip(".-")
            where = f"{path.relative_to(repo)}:{n}"
            if cite not in targets:
                problems.append(f"{where}: citation {cite} points at no section or label")
            elif line[m.start() - 1 : m.start()] != "`" or line[m.start() + len(cite) : m.start() + len(cite) + 1] != "`":
                problems.append(f"{where}: citation {cite} is not in backticks")

for p in problems:
    print(p)
print(f"{len(problems)} problem(s) in {len(rule_files)} rule files, {len(targets)} citable targets")
sys.exit(1 if problems else 0)
