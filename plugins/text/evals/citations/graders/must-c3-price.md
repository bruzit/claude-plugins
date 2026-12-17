---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:€\s?18\b(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}€\s?18\b(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.net\/price-list)'
flags: im
---
