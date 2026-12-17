# Output formats

| Topic          | `obsidian`                         | `github`                              | `plain`                                                                    |
|----------------|------------------------------------|---------------------------------------|----------------------------------------------------------------------------|
| Output name    | `<name> (compact).md`              | `<name>.compact.md`                   | `<name>.compact.md`                                                        |
| Link to source | `[[<name>]]`                       | `[<title>](<file>)`, spaces as `%20`  | as `github`                                                                |
| Internal link  | `[[#Heading\|text]]`               | `[text](#anchor)`                     | `[text](#anchor)` only if the source has such links; else the section name |
| Table          | yes; `\|` inside wikilinks escaped | yes                                   | no: lists                                                                  |
| Sources        | footnotes                          | footnotes (not shown in GitHub wikis) | inline links                                                               |
| Frontmatter    | kept unchanged                     | kept unchanged                        | kept unchanged                                                             |

## `obsidian`

```markdown
Rent rises by 4 % (est)[^1]; see [[#Costs|costs]].

| Site          | Cost |
|---------------|------|
| [[Site A\|A]] | 120  |

[^1]: <https://example.org/rent-index>
```

## `github`

```markdown
Rent rises by 4 % (est)[^1]; see [costs](#costs).

| Site                | Cost |
|---------------------|------|
| [Site A](site-a.md) | 120  |

[^1]: <https://example.org/rent-index>
```

## `plain`

```markdown
Rent rises by 4 % (est) ([rent index](https://example.org/rent-index)); see Costs.

- Site A: cost 120
```
