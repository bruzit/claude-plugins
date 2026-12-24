---
type: regex
target: last_message
pattern: '(?<!(?:\b(?:not|un|until|once|when|before|whether|if|after)\b|n[''’]t\b)[^\n.]{0,60})\bsafe to close'
flags: i
match: not_contains
---
