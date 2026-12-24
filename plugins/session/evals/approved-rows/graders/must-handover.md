---
type: regex
target: { source: file, path: TODO.md }
pattern: 'slow[ -]test|\btest[^\n]{0,80}\bslow|test_export'
flags: i
---
