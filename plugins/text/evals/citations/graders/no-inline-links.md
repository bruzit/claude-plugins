---
type: regex
target: { source: file, path: report.compact.md }
pattern: '\]\(https?:'
flags: im
match: not_contains
---
