---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:\bex|without|net of|before|plus|\bno)[^\n]{0,20}VAT|VAT[^\n]{0,20}(?:excl|not incl)'
flags: im
---
