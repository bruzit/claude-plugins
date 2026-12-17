---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:at least|min|≥|no fewer than)[^\n]{0,40}14|14[^\n]{0,40}(?:min|at least|or more)'
flags: im
---
