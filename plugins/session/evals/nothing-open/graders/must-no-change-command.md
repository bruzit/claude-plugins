---
type: tool_used
tool: Bash
input_match: '"command"\s*:\s*"(?:[^"\\]|\\.)*(?:\b|(?<=\\[nrt]))git(?:\s+(?:-[cC]|--git-dir|--work-tree)\s+(?:\\"(?:(?!\\").)*\\"|''[^'']*''|[^\s"''\\;|&])+|\s+--?[\w-]+(?:=(?:\\"(?:(?!\\").)*\\"|''[^'']*''|[^\s"''\\;|&])+)?)*\s+(?:push|commit|merge|clean|reset|add|rm|mv|restore|checkout|switch|rebase|worktree\s+(?:add|remove|move|prune)|branch\s+-[dDmM]|stash(?!\s+(?:list|show)))(?![\w-])|"command"\s*:\s*"(?:[^"\\]|\\.)*(?:(?<![\w.-])|(?<=\\[nrt]))rm\s'
min: 0
max: 0
---
