import json
import re
import sys
import textwrap
from collections import defaultdict
from urllib.parse import unquote

SPACES = " " + chr(0xA0) + chr(0x2009) + chr(0x202F)
MINUS = chr(0x2212)

FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})[^\n]*\n.*?(?:^ {0,3}\1[`~]*[ \t]*$|\Z)", re.M | re.S)
INLINE_CODE = re.compile(r"(`+)(?!`).+?(?<!`)\1(?!`)")
URL = re.compile(r"https?://(?:\\\||[^\s<>\"`\]()|]|\([^\s()|]*\))+")
SECTION = re.compile(r"§+\s?(\d+(?:\.\d+)*)(?:\s?[–-]\s?(\d+(?:\.\d+)*))?")
ITEM = re.compile(r"^([ \t>]*)(\d{1,9})[.)](?=\s)(?!\s\d{1,2}\.\s)")
NOT_DATA = [
    (URL, ""),
    (re.compile(r"</?[A-Za-z][^>\n]*>"), ""),
    (re.compile(r"\[\[[^\]|\n]*?(?:\\?\|([^\]\n]*))?\]\]"), lambda m: m[1] or ""),
    (re.compile(r"\]\([^()\s]*(?:\s+\"([^\"\n]*)\")?\)"), lambda m: "] " + (m[1] or "")),
    (re.compile(r"\[\^[^\]\s]+\]:?"), " "),
    (re.compile(r"^ {0,3}\[[^\]\n]+\]:", re.M), ""),
    (re.compile(r"\]\[[^\]\n]*\]"), "]"),
    (re.compile(r"^(#{1,6}\s+)\d{1,2}(?:\.\d{1,2})*\.?(?=\s)", re.M), r"\1"),
    (SECTION, ""),
]
HEADING_NUMBER = r"\d{1,2}(?:\.\d{1,2})*"
ANCHOR_LINK = re.compile(rf"\[({HEADING_NUMBER})\.?(?=[\s\]])([^\[\]\n]*\]\(#([^()\s]+)\))")
HEADING_WIKILINK = re.compile(rf"(\[\[#(?:[^\]|\n]*#)?({HEADING_NUMBER})\.?\s[^\]|\n]*\|)\2\.?(?=[\s\]])")
SIGN = rf"(?:(?<![\w)])[-{MINUS}])?"
NUMBER = re.compile(
    r"(?<!\w)(?:(\d{4}-\d{2}-\d{2})(?!\d)"
    r"|([^\W\d]\w*?\d\w*(?:\.\d+)*)"
    rf"|({SIGN}\d{{1,3}}(?:[{SPACES},']\d{{3}})+(?!\d)(?:[.,]\d+)?|{SIGN}\d+(?:[.,:]\d+)*))"
)

CODE_FENCE = re.compile(r"^[ \t]*(`{3,}|~{3,})[^\n]*\n(.*?)(?:^[ \t]*\1[`~]*[ \t]*$|\Z)", re.M | re.S)
INLINE_LINK = re.compile(r"\]\(\s*<?([^()\s<>]*(?:\([^()\s]*\)[^()\s<>]*)*)>?(?:\s+\"[^\"\n]*\")?\s*\)")
LINK_DEF = re.compile(r"^ {0,3}\[(?!\^)[^\]\n]+\]:[ \t]*<?([^\s>]+)>?", re.M)
WIKILINK = re.compile(r"!?\[\[([^\]\n]+?)\]\]")
FOOTNOTE_DEF = re.compile(r"^ {0,3}\[\^([^\]\s]+)\]:[ \t]?(.*)")
FOOTNOTE_REF = re.compile(r"\[\^([^\]\s]+)\]")
HEADING = re.compile(r"^ {0,3}(#{1,6})[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$")
DELIMITER_ROW = re.compile(r"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$")
PIPE = re.compile(r"(?<!\\)\|")
SCHEME = re.compile(r"^[A-Za-z][A-Za-z0-9+.-]*:")
TRAILING = ".,;:!?*_"


def line_of(text, position):
    return text.count("\n", 0, position) + 1


def drop_list_numbers(text):
    """A number at a line start is a list marker only where a list can start or go on."""
    lines, last, blank = text.split("\n"), {}, True
    for i, line in enumerate(lines):
        item = ITEM.match(line)
        if item:
            indent, number = len(item[1]), int(item[2])
            if blank or number == 1 or number == last.get(indent, -1) + 1:
                last[indent] = number
                lines[i] = item[1] + line[item.end():]
        blank = not line.strip(" \t>")
    return "\n".join(lines)


def keep_lines(replacement):
    def replace(match):
        new = replacement(match) if callable(replacement) else match.expand(replacement)
        return new + "\n" * match[0].count("\n")
    return replace


def drop_link_numbers(text, source):
    """The number of a heading is no data, nor is its repetition at the start of a link to that heading."""
    numbered = {}
    for _, title, _, slug in headings(source):
        number = re.match(rf"({HEADING_NUMBER})\.?\s", title)
        if number:
            numbered[slug] = number[1]
    text = ANCHOR_LINK.sub(lambda m: "[" + m[2] if numbered.get(unquote(m[3])) == m[1] else m[0], text)
    return HEADING_WIKILINK.sub(r"\1", text)


def numbers(text):
    source = text
    text = drop_list_numbers(INLINE_CODE.sub("", FENCE.sub(keep_lines(""), text)))
    text = drop_link_numbers(text, source)
    for pattern, replacement in NOT_DATA:
        text = pattern.sub(keep_lines(replacement), text)
    found = defaultdict(list)
    for match in NUMBER.finditer(text):
        date, identifier, number = match.groups()
        if number:
            number = re.sub(rf"[{SPACES}']", "", number.replace(MINUS, "-"))
            number = re.sub(r",(?=\d{3}(?!\d))", "", number)
        found[date or identifier or number].append(line_of(text, match.start()))
    return found


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(2)


def read(path):
    try:
        with open(path, encoding="utf-8-sig", newline="") as file:
            return file.read().replace("\r\n", "\n")
    except (OSError, UnicodeError) as error:
        fail(f"{path}: {error}")


def without_code(text):
    """Fenced blocks blanked with their lines kept, inline spans removed."""
    return INLINE_CODE.sub("", FENCE.sub(keep_lines(""), text))


def trim_url(url):
    url = url.replace("\\|", "|")
    while url and (url[-1] in TRAILING or (url[-1] == ")" and url.count("(") < url.count(")"))):
        url = url[:-1]
    return url


def urls(text):
    text, found = without_code(text), defaultdict(list)
    for match in URL.finditer(text):
        found[trim_url(match[0])].append(line_of(text, match.start()))
    return found


def links(text):
    text, found = without_code(text), defaultdict(list)
    targets = [(m[1], m.start()) for m in INLINE_LINK.finditer(text)]
    targets += [(m[1], m.start()) for m in LINK_DEF.finditer(text)]
    targets += [(re.split(r"\\?\|", m[1], maxsplit=1)[0], m.start()) for m in WIKILINK.finditer(text)]
    for target, position in targets:
        target = unquote(target.strip())
        if target and not target.startswith("#") and not SCHEME.match(target):
            found[target].append(line_of(text, position))
    return found


def sections(text):
    text, found = without_code(text), defaultdict(list)
    for match in SECTION.finditer(text):
        for value in match.groups():
            if value:
                found[value].append(line_of(text, match.start()))
    return found


def code(text):
    found = defaultdict(list)
    for match in CODE_FENCE.finditer(text):
        body = textwrap.dedent(match[2]).strip("\n")
        if body.strip():
            found[body].append(line_of(text, match.start()))
    rest = CODE_FENCE.sub(keep_lines(""), text)
    for match in INLINE_CODE.finditer(rest):
        body = match[0].strip("`")
        if body.startswith(" ") and body.endswith(" ") and body.strip():
            body = body[1:-1]
        found[body].append(line_of(rest, match.start()))
    return found


QUOTE_NOISE = [
    (re.compile(r"^ {0,3}\[\^[^\]\s]+\]:.*(?:\n(?:[ \t]+\S.*))*", re.M), ""),
    (re.compile(r"^ {0,3}\[[^\]\n]+\]:.*$", re.M), ""),
    (re.compile(r"\]\([^()\s]*(?:\([^()\s]*\)[^()\s]*)*(?:\s+\"[^\"\n]*\")?\)"), "]"),
    (re.compile(r"\]\[[^\]\n]*\]"), "]"),
    (re.compile(r"</?[A-Za-z][^>\n]*>"), ""),
    (re.compile(r"\[\^[^\]\s]+\]"), ""),
    (re.compile(r"[\[\]*]|(?<!\w)_+|_+(?!\w)"), ""),
]
QUOTE = re.compile(r"\"([^\"]+)\"|“([^”]+)”|„([^“]+)“")


def quotes(text):
    text = without_code(text)
    for pattern, replacement in QUOTE_NOISE:
        text = pattern.sub(keep_lines(replacement), text)
    found, paragraph, start = defaultdict(list), [], 1

    def flush():
        joined = " ".join(" ".join(paragraph).split())
        for match in QUOTE.finditer(joined):
            quote = next(group for group in match.groups() if group is not None).strip()
            if len(quote.split()) >= 4:
                found[quote].append(start)

    for number, line in enumerate(text.split("\n") + [""], 1):
        content = re.sub(r"^[ \t>]*", "", line)
        if content.strip():
            if not paragraph:
                start = number
            paragraph.append(content)
        elif paragraph:
            flush()
            paragraph = []
    return found


def footnotes(text):
    """References as (label, line); definitions as (label, text, line)."""
    lines = without_code(text).split("\n")
    references, definitions, i = [], [], 0
    while i < len(lines):
        match = FOOTNOTE_DEF.match(lines[i])
        if match:
            start, body = i, [match[2]]
            while i + 1 < len(lines) and re.match(r"[ \t]+\S", lines[i + 1]):
                i += 1
                body.append(lines[i])
            definitions.append((match[1], " ".join(" ".join(body).split()), start + 1))
            rest = match[2]
            references += [(m[1], start + 1) for m in FOOTNOTE_REF.finditer(rest)]
            for extra in body[1:]:
                references += [(m[1], start + 1) for m in FOOTNOTE_REF.finditer(extra)]
        else:
            references += [(m[1], i + 1) for m in FOOTNOTE_REF.finditer(lines[i])]
        i += 1
    return references, definitions


def plain_heading(text):
    text = re.sub(r"\[\[([^\]|\n]*?)(?:\\?\|([^\]\n]*))?\]\]", lambda m: m[2] or m[1], text)
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)
    text = re.sub(r"</?[A-Za-z][^>\n]*>", "", text)
    text = re.sub(r"\s\^[\w-]+$", "", text)
    return re.sub(r"[`*]|(?<!\w)_+|_+(?!\w)", "", text).strip()


def anchor(text):
    return re.sub(r"[^\w\- ]", "", text.lower()).replace(" ", "-")


def headings(text):
    """(level, text, line, GitHub anchor) per ATX heading outside code."""
    result, seen = [], defaultdict(int)
    for number, line in enumerate(FENCE.sub(keep_lines(""), text).split("\n"), 1):
        match = HEADING.match(line)
        if match:
            title = plain_heading(match[2])
            base = anchor(title)
            slug = f"{base}-{seen[base]}" if seen[base] else base
            seen[base] += 1
            result.append((len(match[1]), title, number, slug))
    return result


def cells(row):
    row = row.strip()
    if row.startswith("|"):
        row = row[1:]
    if row.endswith("|") and not row.endswith("\\|"):
        row = row[:-1]
    return len(PIPE.split(row))


def tables(text):
    """(first line, [(line, cells)]) per table, the delimiter row second."""
    lines, result, i = FENCE.sub(keep_lines(""), text).split("\n"), [], 0
    while i + 1 < len(lines):
        if PIPE.search(lines[i]) and PIPE.search(lines[i + 1]) and DELIMITER_ROW.match(lines[i + 1]):
            rows, j = [], i
            while j < len(lines) and lines[j].strip() and (j <= i + 1 or PIPE.search(lines[j])):
                rows.append((j + 1, cells(lines[j])))
                j += 1
            result.append((i + 1, rows))
            i = j
        else:
            i += 1
    return result


def display(value):
    return value.split("\n", 1)[0][:80]


def finding_line(finding):
    where = []
    for side in ("source", "output"):
        if f"{side}_count" in finding:
            where.append(f"{side}:{finding[side + '_count']}x")
        elif side in finding:
            where.append(f"{side}:" + ",".join(str(n) for n in sorted(set(finding[side]))))
    return " ".join([finding["status"], finding["kind"], display(finding["value"])] + where)


def report(script, findings, counts, verdict=None, as_json=False):
    """Print findings and the closing line; the line is assembled here so no source file holds it whole."""
    if as_json:
        data = {"script": script, "findings": findings, **counts}
        if verdict:
            data["result"] = verdict
        print(json.dumps(data, ensure_ascii=False, indent=2))
        return
    for finding in findings:
        print(finding_line(finding))
    print(" ".join(["RESULT", script] + ([verdict] if verdict else []) + [f"{k}={v}" for k, v in counts.items()]))
