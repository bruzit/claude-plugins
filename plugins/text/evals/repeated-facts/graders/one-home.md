---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:[\s\S]*?48,500){3}'
flags: im
match: not_contains
---
