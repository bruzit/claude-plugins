---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:31\s?%(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}31\s?%(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.org\/city-survey)'
flags: im
---
