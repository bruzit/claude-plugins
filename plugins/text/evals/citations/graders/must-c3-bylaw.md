---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:(?:loading bays?[^\n%\[]{0,20}free|free[^\n%\[]{0,20}loading bays?)(?:(?!\[\^)[^\n%]){0,60}?\[\^(\w+)\]|\[\^(\w+)\][^\n%\[]{0,60}(?:loading bays?[^\n%\[]{0,20}free|free[^\n%\[]{0,20}loading bays?)(?![^\n%\[]{0,60}\[\^))(?=[\s\S]*^\[\^\1\2\]:[^\n]*example\.org\/bylaw)'
flags: im
---
