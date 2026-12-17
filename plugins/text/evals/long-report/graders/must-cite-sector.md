---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:42\s?%(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}42\s?%(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.org\/sector-study)'
flags: im
---
