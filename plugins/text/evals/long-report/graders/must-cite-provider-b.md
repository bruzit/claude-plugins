---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:€\s?5,100(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}€\s?5,100(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.net\/provider-b\/pricing)'
flags: im
---
