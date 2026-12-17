---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:at most|max|up to|≤|cap|no more than|limit)[^\n]{0,40}45|45[^\n]{0,40}(?:max|at most|cap|limit)'
flags: im
---
