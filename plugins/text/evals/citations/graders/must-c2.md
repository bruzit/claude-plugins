---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:27\s?%(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}27\s?%(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.com\/operator-report)'
flags: im
---
