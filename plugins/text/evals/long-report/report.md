# Harbour Youth Sailing Trust: replacing the volunteer rota system

## Introduction

The trust runs sailing sessions for young people from the harbour on most evenings between spring and autumn, and on weekends through the winter. Every session needs instructors, safety boat drivers and shore helpers, and all of them are volunteers. Their shifts are planned in an online rota system that the trust has used for many years.

The operations group was asked to look at replacements for that system, because the current provider has announced that it will stop developing the product and the coordinators find it hard to use. This report describes the problem, the options the group looked at, the costs, the risks and the recommendation. It ends with the decision the board needs to take.

## The problem today

The current system was set up when the trust had a handful of coordinators and a small pool of volunteers. Since then the trust has added new sites, new session types and a training programme for young instructors. The system cannot model any of these well. Coordinators keep side lists in spreadsheets and move volunteers between shifts by hand.

We estimate that coordinators spend 5 hours a week on manual rota changes, based on 3 of 11 coordinators. The group asked the three coordinators who run the busiest sites to keep a diary for a month, and the other coordinators were not asked.

One coordinator described the work in the staff survey ([survey results](https://example.org/trust/survey-results)):

> I spend my Sunday evenings moving names between shifts instead of talking to the volunteers who make the sessions happen.

The current contract ends on 31 March 2028. The provider will keep the system running until then but has said it will not add any features.

Volunteers have their own complaints. The current system works only on a desktop browser, so many volunteers wait until they are at home to check their shifts. Swaps are arranged by email or in group chats, and the coordinator then has to enter each change by hand. When a swap is missed, a session can start without a safety boat driver, and the instructor on duty has to cancel or shorten it.

The coordinators also lose time at the start of each season, when new volunteers join and the training programme moves young instructors into new roles. The current system has no way to record that a volunteer has passed a course, so coordinators check paper certificates before each shift.

## What the group looked for

The group agreed on a short list of needs before it spoke to any provider:

- volunteers can see and swap their own shifts on a phone;
- coordinators can set the skills a shift needs, such as a powerboat licence;
- the system sends reminders by email and text message;
- the data stays in the European Economic Area, in line with the [data protection guidance](https://example.org/data-guidance);
- the trust can export all its data at any time.

A sector study found that 42 % of youth clubs use online rotas ([sector study](https://example.org/sector-study)). The group used the study's list of common features as a check, not as a requirement.

## The options

The group looked at four providers and spoke to two in depth. The other two did not offer a way to model skills, so the group did not take them further.

| Topic                | Provider A                                                     | Provider B                                                     |
|----------------------|----------------------------------------------------------------|----------------------------------------------------------------|
| Price per year       | €6,400                                                         | €5,100                                                         |
| Skills on shifts     | yes                                                            | yes, with a paid add-on                                        |
| Phone app            | yes                                                            | web page only                                                  |
| Data location        | European Economic Area                                         | European Economic Area                                         |
| Security information | [Provider A security](https://example.com/provider-a/security) | [Provider B security](https://example.net/provider-b/security) |

Provider A charges €6,400 a year ([Provider A pricing](https://example.com/provider-a/pricing)). The price covers all coordinators and volunteers, the phone app and reminders by email. Text messages are billed per message.

Provider B charges €5,100 a year ([Provider B pricing](https://example.net/provider-b/pricing)). Skills on shifts need an add-on, and Provider B did not give a price for it during the talks.

Provider B's price is likely to rise by 8 % at renewal. The sales contact said this in the second meeting and did not put it in writing.

The vendor says uptime is 99.9 %; we have not verified this. Provider A gave the figure in its sales pack, and the group did not find an independent report.

## Moving the data

Both providers can import a file exported from the current system. The current provider documents the export in its help pages ([export guide](https://example.com/current-system/export)). The group tested the export with the following settings:

```yaml
export:
  format: csv
  include: [volunteers, shifts, skills, notes]
  encoding: utf-8
```

The test file loaded into the trial accounts of both providers without errors. The export may lose the notes field for about 120 older records. These records were created before the current provider changed its database, and the help pages do not say how to recover them.

Provider A probably needs 3 weeks for the data migration. Provider A has offered to do the import itself and check the result with the coordinators.

## Costs

Provider A costs €6,400 a year, which is more than the current system. The difference comes from the phone app and the skills model, which the trust would otherwise have to buy as add-ons.

Support costs may rise to about €900 a year after the first year. Provider A includes support in the first year and has not set a price for later years.

Training could take roughly 2 evenings per coordinator. Provider A runs online sessions, and the group would ask the most experienced coordinator to help the others.

Neither provider charges for the import. Both would charge for extra work if the trust asked them to clean the data first, and the group does not expect to need that.

The treasurer will add the running cost to next year's budget once the board decides. The trust has a reserve for systems, and the move would not need a special appeal.

## Volunteers

Around 70 % of volunteers might use the phone app. The group based this on how many volunteers open the reminder emails on a phone today. The rest would keep using the web page or ask a coordinator.

The trust's [accessibility statement](https://example.org/trust/accessibility) commits it to tools that work with screen readers. Provider A's app passed a short check by a volunteer who uses one. The group did not test Provider B's web page in the same way.

## Timeline

| Step                        | Date             |
|-----------------------------|------------------|
| Board decision              | 15 January 2028  |
| Contract signed             | 31 January 2028  |
| Data migration and training | February 2028    |
| Current contract ends       | 28 February 2028 |
| Go-live of the new system   | 3 April 2028     |

The new system goes live on 3 April 2028, before the start of the spring evening sessions. Volunteers will get a link to the new system and a short guide two weeks earlier.

## Risks

- The data migration may overrun if the notes field cannot be recovered. The coordinators would then copy the most important notes by hand.
- Provider A is a small company. The group read its last annual accounts and found no warning signs, but the trust would depend on one supplier.
- Coordinators may keep their spreadsheets after the move. The group suggests that the operations lead checks this a month after go-live.

## Communication

The operations lead will write to all volunteers once the board has decided. The message will explain why the trust is changing the system, what stays the same and when the new system starts. Coordinators will mention the change at the end of each session in the weeks before go-live, and the trust will add a page to its website with short answers to common questions.

Parents of young sailors do not use the rota system and will not be affected. The trust will still mention the change in its newsletter, because some parents also volunteer as shore helpers.

## Recommendation

The group recommends Provider A at €6,400 a year, with go-live on 3 April 2028. Provider A meets every need on the list without add-ons, and its phone app answers the main complaint from volunteers. Provider B is cheaper, but the price of the skills add-on and the renewal rise are not known.

The board discussed the system briefly at its last meeting ([board minutes](https://example.net/trust/board-minutes)) and asked for this report before taking a decision.

## Decision needed

The board must choose a provider by 15 January 2028, so that the contract can be signed and the data moved before the spring sessions. If the board wants more information, the group can ask both providers for a second demonstration in the first week of January.
