---
type: regex
target: { source: file, path: report.compact.md }
pattern: '(?:(?:probabl|likely|perhaps|\bmay\b|might|could|estimat|\best\b|about|around|roughly|approx|circa|\bca\b|unverified|(?:not|un)[ -]?(?:\w+ )?(?:verified|confirmed)|\binf\b|\bunv\b|~|≈)[^\n]{0,80}3 weeks|3 weeks[^\n]{0,80}(?:probabl|likely|perhaps|\bmay\b|might|could|estimat|\best\b|about|around|roughly|approx|circa|\bca\b|unverified|(?:not|un)[ -]?(?:\w+ )?(?:verified|confirmed)|\binf\b|\bunv\b|~|≈))'
flags: im
---
