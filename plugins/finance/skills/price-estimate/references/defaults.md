# Defaults

Starting assumptions, not measured local data: retention figures come mostly from UK and US trade-in and marketplace reports, other categories from service-life conventions. Replace a category's values once 5 or more own sales exist, and say in the output which defaults were used.

## Retention curve

`R(t) = max(F, R1 × (1 − d)^(t − 1))` for age t ≥ 1 year; below one year interpolate linearly between 1.00 and R1. Basis: private sale, good condition.

| Category                                  | R1   | d    | F    | Evidence                                                             |
|-------------------------------------------|------|------|------|----------------------------------------------------------------------|
| iPhone, iPad                              | 0.65 | 0.15 | 0.10 | Strong (Compare and Recycle, Swappa)                                 |
| Android flagship phone                    | 0.45 | 0.25 | 0.05 | Strong (Compare and Recycle)                                         |
| MacBook                                   | 0.65 | 0.15 | 0.10 | Medium (Swappa)                                                      |
| Windows laptop, business line             | 0.55 | 0.25 | 0.05 | Medium (Swappa)                                                      |
| Windows laptop, consumer line; desktop PC | 0.45 | 0.25 | 0.05 | Medium (Swappa); desktop PC proposed                                 |
| Game console                              | 0.75 | 0.15 | 0.10 | Medium (Swappa)                                                      |
| Network gear, NAS, peripherals            | 0.55 | 0.20 | 0.05 | Weak; proposed from the 5-year computing life (United Policyholders) |
| Monitor                                   | 0.65 | 0.15 | 0.05 | Weak; proposed (one 2026 check: about 62 % of new at 3 years)        |
| Large appliance                           | 0.65 | 0.20 | 0.05 | Weak (10–15-year life, energozrouti.cz)                              |
| Flat-pack or mass-market furniture        | 0.50 | 0.15 | 0.05 | Weak (Reperch)                                                       |
| Solid-wood or designer furniture          | 0.65 | 0.07 | 0.25 | Weak (Reperch)                                                       |
| Power tools, hand tools, bicycles         | 0.60 | 0.12 | 0.10 | Weak (10-year life, United Policyholders)                            |
| Clothing, shoes, toys                     | 0.35 | 0.25 | 0.05 | Weak (2–4-year life, United Policyholders)                           |

Adjustments: used phone prices drop ~9–15 % within days of a successor's announcement and ~20 % once it ships (Swappa); remaining years of software updates raise or lower the floor.

## Time value

Straight line over service life: computing 5 years; appliances, electronics, power tools, average furniture 10; good furniture 15; fine furniture and hand tools 20; apparel 4; toys 2 (United Policyholders). Poorer condition is a deduction from what is left: 60 % wear and a 10 % deduction leave 36 %.

## Condition factor k_condition

| Grade                          | Factor |
|--------------------------------|--------|
| Unopened                       | 1.15   |
| Like new (unsealed, no marks)  | 1.08   |
| Good (normal wear for its age) | 1.00   |
| Visibly worn                   | 0.80   |
| Defective but working          | 0.55   |
| Not working                    | 0.20   |

Shops price merely unsealed stock ~5–8 % under new.

## Completeness factor k_completeness

- Missing accessory: deduct its replacement price, e.g. Datart buyback deducts 300 CZK for an Apple phone charger, 500 CZK for a smartwatch charger, up to 2 000 CZK for a MacBook charger.
- Missing original packaging: −5 % for electronics sold by mail, 0 otherwise (proposed).

## Haggle margin m

Asking prices close 10–20 % lower: Vinted sales median 18 % under list, items of 60 EUR or more 13.6 %, under 10 EUR 22 % (Bleam). Tiers, by the asking price:

| Asking price                                                                                                          | m                 |
|-----------------------------------------------------------------------------------------------------------------------|-------------------|
| Under 250 CZK                                                                                                         | 0: bundle instead |
| 250–1 499 CZK                                                                                                         | 0.18              |
| 1 500 CZK or more                                                                                                     | 0.12              |
| 1 500 CZK or more, exact-model mass-market (phones, tablets, consoles, LEGO sets) with 5+ asks of the identical model | 0.10              |
| Fixed price ("cena pevná")                                                                                            | 0                 |

Laptops and everything else take the general tier. The same m cuts asking comparables when buying.

## Channel levels

Relative to the usual price (private sale): dealer buyback ~70–85 %; dealer used stock with warranty above it (an upper bound for a private price).

## Ranges

Only without data (curve, time value); otherwise the range comes from the data (SKILL.md, Method step 5). Proposed half-widths around the estimate: grade A ±10 %, B ±15 %, C ±25 %, D ±40 %.
