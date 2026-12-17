# Czech Republic

No public source of sold prices for general second-hand goods exists, so combine a new-price source, at least one used-price source and, for electronics, a buyback quote.

## Price sources

Access, checked 2026-12: `agent reads` = open single public pages; `user pastes` = ask the user for the prices, reason in brackets. Prices the user pastes from any site for their own use are accepted.

| Source                                                      | Gives                                                               | Use for                                        | Limits                                                              | Access                                                                                                   |
|-------------------------------------------------------------|---------------------------------------------------------------------|------------------------------------------------|---------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------|
| Heureka.cz, Zboží.cz                                        | Current shop offers; Heureka price history                          | Replacement cost new; fair-price check         | Lowest historical line can be a price nobody could buy at           | `user pastes` (blocked; JavaScript)                                                                      |
| Hlídač shopů                                                | Real selling-price history of large e-shops, 90-day "real discount" | Checking a discount; price on a past date      | Listed shops only                                                   | `user pastes` (JavaScript)                                                                               |
| Alza second-hand and similar outlets                        | Graded opened (24 months' warranty), like new (21), used (12)       | Upper bound for a private used price           | Dealer price with warranty and returns                              | `user pastes` (blocked)                                                                                  |
| Buyback calculators: Alza, Datart, Mobil Pohotovost, Smarty | Instant quote by model and condition                                | Buyback value; walk-away price                 | Phones, tablets, laptops, consoles, watches; final after inspection | `user pastes` (blocked; interactive form)                                                                |
| Aukro                                                       | Ended auctions (agreed prices) and fixed-price offers               | Sold comparables for electronics, collectables | Collector bidding can distort                                       | `user pastes` (robots.txt)                                                                               |
| Bazoš                                                       | Asking prices                                                       | Bulky and local goods                          | Asking only; apply the haggle cut; stale ads signal overpricing     | `agent reads` single ads, not searches or filters (robots.txt); leave out seller names and phone numbers |
| Sbazar, Facebook Marketplace                                | Asking prices                                                       | Bulky and local goods                          | Asking only; apply the haggle cut; stale ads signal overpricing     | `user pastes` (robots.txt; login)                                                                        |
| Vinted                                                      | Asking prices                                                       | Clothing, small household goods                | Apply the haggle cut                                                | `user pastes` (robots.txt)                                                                               |
| eBay sold listings, Kleinanzeigen                           | Sold and asking prices abroad                                       | Rare items                                     | Convert currency; local prices differ                               | `user pastes` (robots.txt; terms)                                                                        |
| Czech Statistical Office CPI                                | Inflation index                                                     | Old price, no comparable new item              | Poor for electronics                                                | `agent reads`                                                                                            |
| Written repair quote                                        | Repair cost                                                         | Damage; repair or replace                      | Dated, in writing                                                   | `user pastes`                                                                                            |

## Legal anchors

Summaries for orientation, not legal or tax advice; verify the current text before relying on one.

- Act 151/1997 Sb. §2 and Decree 441/2013 Sb. §1a: property is valued at the usual price (obvyklá cena), from at least 3 agreed prices of the same or similar items, with reasoned adjustments.
- Civil Code §2969(1): damage to a thing is based on its usual price at the time of damage and on what is reasonably spent to restore its function; Supreme Court 25 Cdo 2651/2021: repair above roughly 130 % of the usual price is uneconomic, then usual price minus salvage.
- Civil Code §2969(2): special-affection value only for damage done wilfully or out of malice.
- Civil Code, used goods: a dealer may shorten defect rights from 24 to 12 months; wear present at handover is not a defect; a private seller gives no consumer protection.
- Income Tax Act §4(1)(c): a private person's sale of movable items is exempt, except vehicles held under a year and former business assets; platforms report sellers with 30+ sales or over 2 000 EUR a year (DAC7).
- Terms: pořizovací cena (purchase price), nová cena (replacement cost new), obvyklá cena (usual price), časová cena (time value), výkupní cena (buyback value), hodnota zbytků (salvage value).
