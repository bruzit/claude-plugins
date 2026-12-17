---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:9\s?%(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}9\s?%(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.com\/insurer)'
flags: im
---
