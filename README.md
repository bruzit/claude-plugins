# BruzIT Claude Tools

[![License](https://img.shields.io/github/license/bruzit/claude-tools)](LICENSE)
[![Last commit](https://img.shields.io/github/last-commit/bruzit/claude-tools)](https://github.com/bruzit/claude-tools/commits)
[![MegaLinter](https://github.com/bruzit/claude-tools/actions/workflows/megalinter.yaml/badge.svg)](https://github.com/bruzit/claude-tools/actions/workflows/megalinter.yaml)
[![Semantic Release](https://github.com/bruzit/claude-tools/actions/workflows/semantic-release.yaml/badge.svg)](https://github.com/bruzit/claude-tools/actions/workflows/semantic-release.yaml)

Claude Code tools: a plugin marketplace with skills for household and small-business tasks, and `countersign`, which runs an agent's plan after your approval.

Maturity: `v0`, best-effort support.

## Features

- Marketplace `bruzit`: [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json).
- Plugin `finance`, skill `price-estimate`: a fair internal price of a thing owned, used or managed by a household or small organization, from its state and the second-hand market. Purposes:
  - `acquire`: is the price of a new or used purchase fair (too cheap to trust, good deal, fair, fair within uncertainty, convenience premium, overpaid); value of a gift or a borrowed item;
  - `value`: what the item is worth now;
  - `sell`: target, listing, quick-sale and walk-away prices; disposal ladder; sell, bundle or give away by break-even; net proceeds by channel;
  - `compare`: residual value for cost of ownership; buy or rent, used or new;
  - `damage`: damage, loss or theft, with the repair-or-total-loss test;
  - `insure`: replacement cost new and value at risk at a site.
- Every amount carries its value type (purchase price, replacement cost new, usual price, time value, buyback, salvage), date, currency and VAT basis, method and confidence grade A to D. Transaction costs (selection, shipping, fees, advertising) are excluded.
- Every reply starts with "Draft, not advice." Not judged in this version: frequent consumables, contracts and tariffs, services, travel, vehicles, collectables, real estate.
- Method: compare first (median of adjusted comparables, asking prices cut by a haggle margin), calculate second (retention curve by category, condition and completeness factors): [`plugins/finance/skills/price-estimate/SKILL.md`](plugins/finance/skills/price-estimate/SKILL.md), [`plugins/finance/skills/price-estimate/references/defaults.md`](plugins/finance/skills/price-estimate/references/defaults.md). Czech price sources and legal anchors: [`plugins/finance/skills/price-estimate/references/sources-cz.md`](plugins/finance/skills/price-estimate/references/sources-cz.md); other countries by analogy.
- Plugin `session`, skill `close`: ends a working session with nothing left behind:
  - collects what is unresolved: open questions, promises, running tasks, uncommitted and unpushed work, worktrees, pull requests, plans, temporary files;
  - shows one table with a proposed resolution per item (do now, hand over, drop, goes on) and changes nothing before you approve it;
  - names what is lost in every row that removes something; if it exists nowhere else, that row needs its own yes;
  - checks again afterwards, then says "Safe to close" or what is still open, and prints the command that ends the session; it does not end it itself.
- Method and limits: [`plugins/session/skills/close/SKILL.md`](plugins/session/skills/close/SKILL.md). Only the text of the skill holds it to these rules, nothing enforces them.
- Script [`countersign`](scripts/countersign), not a plugin: work with Bitwarden secrets that a session may prepare but never see. This version unlocks the vault, lists its structure, and, after your approval, shows you a secret a session asked for, writes it to a `.env` file or a file of its own, such as a private key, or changes the name, username, URLs with their match detection, and text fields of a login:
  - `countersign serve` runs in your own terminal, unlocks Bitwarden there and keeps the session key in its memory; `q`, end of input, Ctrl-C or closing the terminal locks the vault;
  - `countersign bw ls [<folder>]`, `bw find <text>` and `bw show <ref>` work in a session while `serve` runs. They print folders, names, usernames, URLs without login and query, the match detection of each URL, field names, text and boolean fields; of a password, TOTP, note, hidden or other field only whether it is set; of a card, identity or SSH key only name and folder;
  - `countersign submit <file>` checks a plan, stores it in `~/.local/state/countersign/spool` and prints its ID; `countersign status [<id> [--wait [<seconds>]]]` prints its state as JSON, without an ID the plans of the last 7 days. `--wait` waits 540 seconds by default, `0` until the decision. Exit codes with an ID: 0 done, 1 unknown, 10 open, 11 failed, 12 closed; a plan still pending after 24 hours counts as closed;
  - `serve` offers each waiting plan for review, the oldest first. It reads Bitwarden again, says in its own words what the plan does and asks `Apply?`: `y` runs it, `r` rejects it with a comment for the session, anything else leaves it waiting, and `l` shows waiting plans again. Title, reason and origin are marked as claimed by the session. What you typed before the question is thrown away;
  - a secret appears on the alternate screen of the terminal until you press a key. The session learns only that the plan is done; of a failed step it gets the command, exit code and masked error text;
  - a `.env` file is written only where your config allows it, and not when Git tracks it or does not ignore it. The review names the file, each key with its source or text, and how many lines are replaced, added and kept. All values are read before the file is touched, and it is replaced at once, with mode `0600`; when anything fails or the file changed after the review, it stays as it was. The session learns path, key names and result;
  - a secret of several lines, such as a private key in a note, is written to a file of its own under the same rules, with its own list of allowed paths. The whole file is replaced; the review says whether it is new or how large it is now;
  - of an existing login a session can have the name, username, URLs, their match detection and text fields changed, never a password, TOTP, note or hidden field. The review shows the old and the new value; an entry that changed since the session looked at it is left alone. All else that `bw` shows of the entry goes back as it was read;
  - `audit.jsonl` in `~/.local/state/countersign` and the system journal (`logger -t countersign`) record every start, decision, shown or written secret, changed entry and lock, with plan ID, hash, reference and path, never a value, literal, change, title, reason or comment;
  - it shows every `bw` and Git command it runs, with its errors and exit code; secret output and the session key are masked;
  - limits:
    - it protects against a careless agent, not against a hostile process of the same user;
    - a secret kept in a name, username, URL path or text field is shown as it is: move it to a password or hidden field first;
    - a shown secret stays visible until you press a key, also to whoever sees your shared screen; a terminal or multiplexer without an alternate screen keeps it in its scrollback;
    - of a secret longer than the window you see only the end: enlarge the window before you approve;
    - control characters in a secret are shown as `?`, and a line below it says so;
    - a written file holds the values as plain text, and whatever runs as you can read it, a session too;
    - the old value of a replaced key, or the old content of a replaced key file, is lost, `countersign` keeps no copy;
    - Bitwarden keeps no old name, username, URL or text field: what a plan replaces or removes is only in the review;
    - `bw edit` does not carry over everything: the setting "autofill on page load" of the login falls back to your default, and what an older `bw` does not know can be lost. `bw` does not show either, so `countersign` cannot tell; update `bw` first;
    - when `bw edit` fails or is stopped after its minute, look at the entry: the change can have reached Bitwarden all the same;
    - after `kill -9` or a power cut during a write a temporary file with the values can stay beside the target, such as `key.AbC123.pem` or `.env.AbC123.plan`; ignore it in Git too, for example with `.env.*` and `*.pem`;
    - an existing target over 16 KiB or with a NUL byte is refused;
    - a target is replaced, not changed: mode, owner and hard links of the old file are not kept;
    - no idle lock: the vault stays open until `serve` ends;
    - Ctrl-C and closing the terminal wait for a running `bw` command, at most about a minute, then lock;
    - after `kill -9` or a power cut no lock runs, and the list without values stays on disk, no longer shown, until the next `serve`; the session key is gone with the process;
    - for a shared entry whose password you may not view, "not set" can mean "not visible".
- Plugin `countersign`, skill `countersign`: tells a session to use that command and never `bw`: [`SKILL.md`](plugins/countersign/skills/countersign/SKILL.md). It does not install the command.

## Requirements

- Claude Code with plugin support ([Claude Code documentation](https://code.claude.com/docs)).
- Optional: web search, to find comparables. The skill opens only sites that allow it and asks you to paste prices from the others; without web search the skill uses the prices you give and its default curves.
- `countersign`: Linux, Bash 5.1 or newer, [Bitwarden CLI](https://bitwarden.com/help/cli/) (`bw`), `jq`, [`yq` 4 by Mike Farah](https://github.com/mikefarah/yq) (not the `yq` package of Ubuntu), `flock`, `setsid` and `logger` (util-linux), `find`, coreutils; `git` for writing files in a repository.

## Installation and Setup

In Claude Code:

```text
/plugin marketplace add bruzit/claude-tools
/plugin install countersign@bruzit
/plugin install finance@bruzit
/plugin install session@bruzit
```

The command `countersign` is not installed by the plugin and `serve` refuses to run from the marketplace clone in `~/.claude/plugins`, which updates by itself. Clone the repository elsewhere and link the command:

```shell
git clone https://github.com/bruzit/claude-tools
mkdir -p ~/.local/bin
ln -s "$PWD/claude-tools/scripts/countersign/countersign" ~/.local/bin/
```

It has its own Bitwarden login, apart from yours, in `~/.local/state/countersign`. The first `countersign serve` asks for email, master password and second factor, later ones only for the master password. For a server other than `bitwarden.com`, set it once before:

```shell
BITWARDENCLI_APPDATA_DIR=~/.local/state/countersign/bw bw config server https://vault.bitwarden.eu
```

To let sessions propose `.env` and key files, name the allowed paths of each step type in `~/.config/countersign/config.yaml`; without them every such plan is refused:

```yaml
env-write: {paths: ["/home/alice/Projects/*/.env.*"]}
file-write: {paths: ["/home/alice/Projects/*/*.private-key.pem"]}
```

`*`, `?` and `[…]` do not match a slash. Either line may be missing. A version of `countersign` that does not know a key refuses the config: update it and restart `serve` before you add `file-write`.

## Usage

Ask in plain words, for example "what is my 3-year-old ThinkPad worth", "was 4 290 CZK a fair price for this NAS", "my laptop was dropped, the repair costs 12 000 CZK, how much damage". Or call the skill: `/finance:price-estimate sell <item>`.

Defaults (retention curves, condition factors, haggle margin) are starting assumptions from public UK, US and Czech sources, not measured local data; replace them with your own sale results when you have five or more per category.

Close a session: "close the session", "is anything left before I leave", or `/session:close`. `/session:close report-only` shows the table and stops. Tasks are handed over to the places your `CLAUDE.md` names, else to an issue or a file.

Unlock Bitwarden: `countersign serve` in a terminal of your own; `q` and Enter locks it. Meanwhile ask a session, for example "which entries are in my Bitwarden folder Infra". The list is made at the start of `serve` and again for every plan; restart it after other changes in the vault.

See a secret: ask a session, for example "show me the NAS password". It submits a plan and names its ID; the review appears in the terminal of `serve`:

```text
Plan 7f3a91c2  sha256 91c2f0a1b2c3  claimed: pid 4711 · "~/Projects/example"
claimed title: "Show the NAS password"
claimed reason: "you asked for it"
Shows you the password of Bitwarden "Infra/NAS admin".
The agent does not get it.
Apply? [y/N/r(eject with comment)]
```

A plan is closed without a question when its entry or field is gone or its entry changed (`stale`), Bitwarden cannot be read, a target file cannot be written or a change does not fit its entry (`not-ready`), it was changed after `submit` (`invalid`) or is over 24 hours old (`expired`); one that was running when `serve` ended is closed as `interrupted`. At its start `serve` deletes plans and their states older than 7 days.

A plan has 1 to 50 steps. The step type `bw-show` names one `password`, `totp` (the current code, not the seed; Bitwarden may ask for a premium account), `notes` or `field:<name>` of an entry:

```yaml
version: 1
title: Show the NAS password
reason: you asked for it
steps:
  - id: nas
    op: bw-show
    from: bw:00000000-0000-4000-8000-000000000001#password
```

The step type `env-write` sets keys of a `.env` file, `from` a reference or as a `literal` text of the session:

```yaml
version: 1
title: Fill .env.plan of example
steps:
  - id: plan
    op: env-write
    path: /home/alice/Projects/example/.env.plan
    values:
      AWS_ACCESS_KEY_ID: {literal: "access-key-id"}
      AWS_SECRET_ACCESS_KEY: {from: "bw:00000000-0000-4000-8000-000000000001#password"}
```

```text
Writes "/home/alice/Projects/example/.env.plan": lines replaced 1, added 1, kept 4
  AWS_ACCESS_KEY_ID: the text "access-key-id", from the session
  AWS_SECRET_ACCESS_KEY (replaced): the password of Bitwarden "Infra/NAS admin"
What the replaced lines hold now is lost for good.
The agent learns only path and names, but all that runs as you can read a file.
Apply? [y/N/r(eject with comment)]
```

- `path` is absolute and has no symbolic link; it names a new or a regular file.
- An existing file must have only comments, empty lines and `KEY=value` or `export KEY=value`, each on one line, and none of the keys to write twice. The line of a replaced key is written anew, without a comment behind the value; other lines stay byte for byte.
- A value is quoted only when needed and so that Bash (`source`) and `dotenv` of [direnv](https://direnv.net) read the same. The step fails for a value with a line break or another control character, and for one that has `'` together with `$`, `\n` or `\r`.

The step type `file-write` writes one secret to a file of its own, the whole note or field:

```yaml
version: 1
title: Write the GitHub App key of example
steps:
  - id: key
    op: file-write
    path: /home/alice/Projects/example/github-app.private-key.pem
    from: bw:00000000-0000-4000-8000-000000000002#notes
```

```text
Writes all of the note of Bitwarden "Infra/GitHub App" to "/home/alice/Projects/example/github-app.private-key.pem" and replaces the whole file, now 1675 bytes.
What the file holds now is lost for good.
The agent learns only the path, but all that runs as you can read a file.
```

The value is written as it is, with exactly one line break at the end. Windows line breaks are kept, and the terminal says so. A blank value or one with a control character other than line breaks and tabs fails the step.

The step type `bw-edit` changes the non-secret fields of one existing login: name, username, URLs with their match detection, and visible text fields:

```yaml
version: 1
title: Follow the new address of example
reason: The provider moved its web mail
steps:
  - id: mail
    op: bw-edit
    target: bw:00000000-0000-4000-8000-000000000001
    rev: 2026-01-02T00:00:00.000Z
    uris:
      replace: {"https://mail.example.com/": "https://mail.example.org"}
  - id: account
    op: bw-edit
    target: bw:00000000-0000-4000-8000-000000000002
    rev: 2026-01-03T00:00:00.000Z
    username: alice@example.org
    uris:
      add: ["https://login.example.org"]
      remove: ["https://login.example.com"]
    fields:
      set: {mfa: totp}
      add: {owner: alice}
```

```text
Changes Bitwarden "Mail/Example mail":
  URL: "https://mail.example.com/" -> "https://mail.example.org"
Changes Bitwarden "Mail/Example account":
  username: "alice@example.com" -> "alice@example.org"
  URL removed: "https://login.example.com"
  URL added: "https://login.example.org"
  field "mfa": "none" -> "totp"
  field "owner" added: "alice"
Warnings of all steps:
  ! "Autofill on page load", if set in a changed login, falls back to your default
New URLs, where Bitwarden fills in the password:
  "https://mail.example.org" in Bitwarden "Mail/Example mail"
  "https://login.example.org" in Bitwarden "Mail/Example account"
Apply? [y/N/r(eject with comment)]
```

- `rev` is the `revision` that `countersign bw show` prints. If it is another one at the review or right before the write, the plan is closed as `stale` and the entry is not written; earlier steps stay done.
- At least one of `name`, `username`, `uris` and `fields`; one step per entry. All changes of a step are written at once.
- `uris`: `replace` (old: new), `remove` and `add`. An old URL is named exactly as it is and must be there once. A replaced URL keeps its place and its match rule, and the review names a rule that is set. A new URL has a scheme, a host and no login, query or fragment. Bitwarden fills in the password where it points, so the review repeats all new URLs right above the question.
- `uris`: `match` sets on which pages Bitwarden offers the password ([match detection](https://bitwarden.com/help/uri-match-detection/)) for a URL that the entry has and the step does not change otherwise: `default` (your own setting in Bitwarden), `base domain`, `host`, `exact` or `never`. `countersign bw show` prints the current ones as `uri_match`, in the order of `uris`. `starts with` and `regular expression` are shown but cannot be set: both can match pages of another host. One step more, for example:

  ```yaml
    - id: host
      op: bw-edit
      target: bw:00000000-0000-4000-8000-000000000001
      rev: 2026-01-02T00:00:00.000Z
      uris:
        match: {"https://mail.example.com": host}
  ```

  ```text
    match of URL "https://mail.example.com": default (your setting) -> host
  Warnings of all steps:
    ! "https://mail.example.com" can be filled in on more pages if your default is never, exact or starts with: match host
  ```

- The review marks with `!` a match that can fill in the password on more pages than before, a new URL that is not `https` or has a Punycode name (`xn--`), and new texts with characters outside ASCII, which can be lookalikes. It repeats these warnings above the question too.
- `fields`: `set` changes a text field that is there once, `add` makes a new one. Hidden, boolean and linked fields are refused.
- A change that changes nothing is refused, and so are entries that are no login.

`title` has up to 120 characters, the optional `reason` up to 200; a step `id` starts with a lower-case letter and has up to 31 of `a-z`, `0-9` and `_`. Refused: unknown and duplicate keys, anchors, aliases, tags, several documents, control and invisible characters, plan files over 64 KiB. A literal and each text of `bw-edit` may have 1000 characters, a `.env` file to change 16 KiB.

## Support

[Open a GitHub issue](../../issues). I answer best effort, as a community project.

## Development

Install the pre-commit hooks once per clone: `pre-commit install` ([pre-commit documentation](https://pre-commit.com)).

Run MegaLinter locally: [BruzIT GitHub Actions and Workflows: Linting](https://github.com/bruzit/github-actions-and-workflows#linting).

Layout: one directory per plugin under `plugins/`, each with `.claude-plugin/plugin.json`, `skills/` and, except `countersign`, `evals/`; unit tests of skill scripts in `tests/`. Tools that are not plugins: one directory each under `scripts/`, with their own `tests/`.

## Testing

Run a plugin's evals: `claude plugin eval plugins/finance --judge-model sonnet`; the default haiku judge fails correct replies. Evals use your Claude plan or API credit. MegaLinter runs the other checks (Integration and Deployment).

The `session` evals build Git repositories and let Claude use the tools that can change them. On Linux they need `bubblewrap` and `socat`, and a temporary folder outside `/tmp`, where the sandbox blocks writes by Bash, and outside `~/.claude`, where the Write tool is denied:

```shell
mkdir -p ~/.cache/claude-eval
TMPDIR=~/.cache/claude-eval claude plugin eval plugins/session --judge-model sonnet --scaffold --allow-tools Bash Write Edit
```

Run the unit tests of the skill scripts: `python3 -m unittest discover -s plugins/finance/tests`.

Run the tests of `countersign`: `bats scripts/countersign/tests`, with `bats`, `bats-assert`, `bats-support`, `git`, `jq` and `yq`; two more run when `direnv` and `python3` are there. They use a fake `bw`, never the real one.

## Integration and Deployment

| Workflow                                                            | Trigger                                        | Purpose                                                                                    |
|---------------------------------------------------------------------|------------------------------------------------|--------------------------------------------------------------------------------------------|
| [BATS](.github/workflows/bats.yaml)                                 | Pull request; weekly, Monday 05:23 UTC; manual | Tests of `countersign`, on pull requests when it changed; required check `Required (BATS)` |
| [MegaLinter](.github/workflows/megalinter.yaml)                     | Pull request                                   | Lint changed files; required check `Required (MegaLinter)`                                 |
| [MegaLinter Scheduled](.github/workflows/megalinter-scheduled.yaml) | Weekly, Monday 06:47 UTC; manual               | Lint the whole codebase                                                                    |
| [Python](.github/workflows/python.yaml)                             | Pull request; weekly, Monday 05:17 UTC; manual | Unit tests of the skill scripts                                                            |
| [Semantic Release](.github/workflows/semantic-release.yaml)         | Push to `main`                                 | Version, changelog and GitHub release via the shared semantic-release action               |

## Contributing

Open a pull request to `main`. Write commits per the [Conventional Commits 1.0.0 specification](https://www.conventionalcommits.org/en/v1.0.0/); semantic-release sets the version and changelog from them.

## License and Copyright

MIT License: [`LICENSE`](LICENSE)  
Copyright © 2026 Martin Bružina

## References

- [Claude Code plugins documentation](https://code.claude.com/docs/en/plugins)
- [BruzIT GitHub Actions and Workflows](https://github.com/bruzit/github-actions-and-workflows)

## Stats

| Metric           | Badges                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
|------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Commits          | [![Commits total](https://img.shields.io/github/commit-activity/t/bruzit/claude-tools?label=commits%20total)](https://github.com/bruzit/claude-tools/commits/main)                                                                                                                                                                                                                                                                                     |
| Issues           | [![Issues open](https://img.shields.io/github/issues/bruzit/claude-tools?label=issues)](https://github.com/bruzit/claude-tools/issues) [![Issues total](https://img.shields.io/github/issues-search?query=repo%3Abruzit%2Fclaude-tools%20is%3Aissue&label=issues%20total)](https://github.com/bruzit/claude-tools/issues?q=is%3Aissue)                                                                                                                 |
| Pull requests    | [![Pull requests open, not draft](https://img.shields.io/github/issues-search?query=repo%3Abruzit%2Fclaude-tools%20is%3Apr%20is%3Aopen%20draft%3Afalse&label=PRs%20open)](https://github.com/bruzit/claude-tools/pulls?q=is%3Apr+is%3Aopen+draft%3Afalse) [![Pull requests total](https://img.shields.io/github/issues-search?query=repo%3Abruzit%2Fclaude-tools%20is%3Apr&label=PRs%20total)](https://github.com/bruzit/claude-tools/pulls?q=is%3Apr) |
| Checks on `main` | [![Checks on main](https://img.shields.io/github/check-runs/bruzit/claude-tools/main?label=checks%20%28main%29)](https://github.com/bruzit/claude-tools/actions?query=branch%3Amain)                                                                                                                                                                                                                                                                   |
| Releases         | [![Latest release](https://img.shields.io/github/v/release/bruzit/claude-tools)](https://github.com/bruzit/claude-tools/releases/latest) [![Commits since latest release](https://img.shields.io/github/commits-since/bruzit/claude-tools/latest)](https://github.com/bruzit/claude-tools/releases)                                                                                                                                                    |
| Community        | ![Stargazers](https://img.shields.io/github/stars/bruzit/claude-tools) [![Forks](https://img.shields.io/github/forks/bruzit/claude-tools)](https://github.com/bruzit/claude-tools/forks) [![Contributors](https://img.shields.io/github/contributors/bruzit/claude-tools)](https://github.com/bruzit/claude-tools/graphs/contributors)                                                                                                                 |
