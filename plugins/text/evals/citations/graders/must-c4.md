---
type: regex
target: { source: file, path: report.compact.md }
pattern: 'covered depot[^.;|\n]{0,20}\[\^'
flags: im
match: not_contains
---
