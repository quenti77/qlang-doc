--" Syntax highlighting of the languages other than qlang (shell, TOML, JSON, SQL, PHP, JavaScript, Python and diffs), done on the server like the qlang one: the same `tk-*` classes, no script. One scanner reads the code and a `Lang` says what its comments, strings and words are, so a language is a table, not a parser; the colouring is approximate. --"
import escape from "./Highlight.q"

struct Lang
    public keywords: map<string, string>
    public comments: array<string>
    public block_open: string
    public block_close: string
    public quotes: array<string>
    public triple: bool
    public fold: bool
    public sigil: string
    public sigil_kind: string
    public key_mark: string
    public caps: bool
end

struct Token
    public kind: string
    public stop: int
end

--" The words of each kind, `[kind, "word word …"]`, as one table of word -> kind. --"
fun table(groups: array<array<string>>) -> map<string, string>
    let out: map<string, string> = {}
    for group in groups do
        for w in group[1].split(" ") do
            out[w] = group[0]
        end
    end
    out
end

let QUOTES = ["\"", "'"]
let QUOTES_TICK = ["\"", "'", "`"]

let BASH = Lang {
    keywords: table([
        ["control", "if then elif else fi for while until do done case esac in select return break continue"],
        ["decl", "function local export declare readonly unset alias source"],
        ["atom", "true false"],
        ["fn", "echo printf cd pwd exit read set shift eval exec test mkdir rm cp mv cat grep sed awk curl git docker make sudo"],
    ]),
    comments: ["#"], block_open: "", block_close: "", quotes: QUOTES, triple: false, fold: false,
    sigil: "$", sigil_kind: "atom", key_mark: "", caps: false,
}

let TOML = Lang {
    keywords: table([["atom", "true false inf nan"]]),
    comments: ["#"], block_open: "", block_close: "", quotes: QUOTES, triple: true, fold: false,
    sigil: "", sigil_kind: "", key_mark: "=", caps: false,
}

let JSON = Lang {
    keywords: table([["atom", "true false null"]]),
    comments: [], block_open: "", block_close: "", quotes: ["\""], triple: false, fold: false,
    sigil: "", sigil_kind: "", key_mark: ":", caps: false,
}

let SQL = Lang {
    keywords: table([
        ["control", "select from where and or not in is like ilike between exists join left right inner outer full cross on using group by order having limit offset union all distinct as case when then else end asc desc returning with"],
        ["decl", "create alter drop truncate table index view insert into update delete values set primary key foreign references unique default constraint database schema begin commit rollback"],
        ["atom", "null true false"],
        ["type", "int integer bigint smallint serial bigserial varchar char text boolean bool date time timestamp timestamptz numeric decimal float double real uuid json jsonb bytea"],
    ]),
    comments: ["--"], block_open: "/*", block_close: "*/", quotes: QUOTES, triple: false, fold: true,
    sigil: "", sigil_kind: "", key_mark: "", caps: false,
}

let PHP = Lang {
    keywords: table([
        ["control", "if else elseif while for foreach do switch case default break continue return try catch finally throw match endif endwhile endforeach endfor"],
        ["decl", "function class interface trait enum const namespace use fn abstract final"],
        ["modifier", "public private protected static new extends implements instanceof clone echo print require require_once include include_once yield readonly global"],
        ["atom", "true false null self parent"],
        ["type", "int float string bool array object mixed void callable iterable never"],
    ]),
    comments: ["//", "#"], block_open: "/*", block_close: "*/", quotes: QUOTES, triple: false, fold: true,
    sigil: "$", sigil_kind: "name", key_mark: "", caps: true,
}

let JAVASCRIPT = Lang {
    keywords: table([
        ["control", "if else for while do switch case default break continue return try catch finally throw yield"],
        ["decl", "function class const let var import export"],
        ["modifier", "new static get set typeof instanceof in of delete void from as async await extends"],
        ["atom", "true false null undefined this super NaN Infinity"],
    ]),
    comments: ["//"], block_open: "/*", block_close: "*/", quotes: QUOTES_TICK, triple: false, fold: false,
    sigil: "", sigil_kind: "", key_mark: "", caps: true,
}

let PYTHON = Lang {
    keywords: table([
        ["control", "if elif else for while break continue return try except finally raise match case with pass yield assert"],
        ["decl", "def class lambda global nonlocal import from as del"],
        ["modifier", "async await"],
        ["opword", "and or not in is"],
        ["atom", "True False None self cls"],
        ["type", "int str float bool list dict set tuple bytes object"],
    ]),
    comments: ["#"], block_open: "", block_close: "", quotes: QUOTES, triple: true, fold: false,
    sigil: "", sigil_kind: "", key_mark: "", caps: true,
}

let LANGS: map<string, Lang> = {
    "bash": BASH, "sh": BASH, "shell": BASH, "zsh": BASH,
    "toml": TOML, "json": JSON, "sql": SQL, "php": PHP,
    "javascript": JAVASCRIPT, "js": JAVASCRIPT, "python": PYTHON, "py": PYTHON,
}

fun span(kind: string, text: string) -> string
    "<span class=\"tk-{kind}\">{escape(text)}</span>"
end

fun is_word_start(c: string) -> bool
    c == "_" or c.is_alpha()
end

fun is_word_char(c: string) -> bool
    c == "_" or c.is_alpha() or c.is_digit()
end

fun is_blank(c: string) -> bool
    c == " " or c == "\n" or c == "\t" or c == "\r"
end

--" Whether `text` is what the code says from `i`. --"
fun matches_at(chars: array<string>, n: int, i: int, text: string) -> bool
    let t = text.chars()
    if t.len() == 0 or i + t.len() > n then
        return false
    end
    let j = 0
    while j < t.len() do
        if chars[i + j] != t[j] then
            return false
        end
        j = j + 1
    end
    true
end

--" The first of `list` that the code says from `i`, or an empty string. --"
fun prefix_at(chars: array<string>, n: int, i: int, list: array<string>) -> string
    for text in list do
        if matches_at(chars, n, i, text) then
            return text
        end
    end
    ""
end

fun line_end(chars: array<string>, n: int, start: int) -> int
    let i = start
    while i < n and chars[i] != "\n" do
        i = i + 1
    end
    i
end

--" Where a block comment that starts at `start` ends, after its closing mark. --"
fun block_end(chars: array<string>, n: int, start: int, lang: Lang) -> int
    let i = start + lang.block_open.len()
    while i < n and not matches_at(chars, n, i, lang.block_close) do
        i = i + 1
    end
    if i >= n then n else i + lang.block_close.len() end
end

--" Where a triple-quoted string that starts at `start` ends, after its closing quotes. --"
fun triple_end(chars: array<string>, n: int, start: int, q: string) -> int
    let three = q + q + q
    let i = start + 3
    while i < n do
        if matches_at(chars, n, i, three) then
            return i + 3
        end
        i = i + if chars[i] == "\\" then 2 else 1 end
    end
    n
end

--" Where a string that starts at `start` ends: after its closing quote, or before the end of its line (only a backtick string spans lines). --"
fun quote_end(chars: array<string>, n: int, start: int, q: string, triple: bool) -> int
    if triple and matches_at(chars, n, start, q + q + q) then
        return triple_end(chars, n, start, q)
    end
    let i = start + 1
    while i < n do
        if chars[i] == q then
            return i + 1
        end
        if chars[i] == "\\" then
            i = i + 2
        elseif chars[i] == "\n" and q != "`" then
            return i
        else
            i = i + 1
        end
    end
    n
end

fun number_end(chars: array<string>, n: int, start: int) -> int
    let i = start
    while i < n and (is_word_char(chars[i]) or chars[i] == ".") do
        i = i + 1
    end
    i
end

fun word_end(chars: array<string>, n: int, start: int) -> int
    let i = start
    while i < n and is_word_char(chars[i]) do
        i = i + 1
    end
    i
end

--" The first character after `i` that is not a space or a tab. --"
fun mark_after(chars: array<string>, n: int, start: int) -> string
    let i = start
    while i < n and (chars[i] == " " or chars[i] == "\t") do
        i = i + 1
    end
    if i < n then chars[i] else "" end
end

fun comment_token(chars: array<string>, n: int, i: int, lang: Lang) -> Token
    if prefix_at(chars, n, i, lang.comments) != "" then
        return Token { kind: "comment", stop: line_end(chars, n, i) }
    end
    if lang.block_open != "" and matches_at(chars, n, i, lang.block_open) then
        return Token { kind: "comment", stop: block_end(chars, n, i, lang) }
    end
    Token { kind: "", stop: i }
end

fun string_token(chars: array<string>, n: int, i: int, lang: Lang) -> Token
    for q in lang.quotes do
        if chars[i] == q then
            let stop = quote_end(chars, n, i, q, lang.triple)
            let is_key = lang.key_mark != "" and mark_after(chars, n, stop) == lang.key_mark
            return Token { kind: if is_key then "type" else "string" end, stop: stop }
        end
    end
    Token { kind: "", stop: i }
end

--" The colour of a word: a keyword, a name that is defined or called, a class by its capital, or a plain name. --"
fun word_kind(lang: Lang, word: string, previous: string, called: bool) -> string
    let key = if lang.fold then word.lower() else word end
    if lang.keywords.has(key) then
        return lang.keywords[key] ?? "name"
    end
    if previous == "def" or previous == "function" then
        return "fndef"
    end
    if previous == "class" or previous == "interface" or previous == "trait" or previous == "enum" then
        return "typedef"
    end
    if called then
        return "fn"
    end
    let first = word.chars()[0]
    if lang.caps and first.is_alpha() and first == first.upper() then "type" else "name" end
end

fun word_token(chars: array<string>, n: int, i: int, lang: Lang, previous: string) -> Token
    let c = chars[i]
    if lang.sigil != "" and c == lang.sigil and i + 1 < n and is_word_char(chars[i + 1]) then
        return Token { kind: lang.sigil_kind, stop: word_end(chars, n, i + 1) }
    end
    if not is_word_start(c) then
        return Token { kind: "", stop: i }
    end
    let stop = word_end(chars, n, i)
    let word = chars.slice(i, stop).join("")
    if lang.key_mark != "" and mark_after(chars, n, stop) == lang.key_mark and not lang.keywords.has(word) then
        return Token { kind: "type", stop: stop }
    end
    Token { kind: word_kind(lang, word, previous, stop < n and chars[stop] == "("), stop: stop }
end

--" The piece of code that starts at `i`; a blank has an empty kind and is kept as it is. --"
fun next_token(chars: array<string>, n: int, i: int, lang: Lang, previous: string) -> Token
    let found = comment_token(chars, n, i, lang)
    if found.kind == "" then
        found = string_token(chars, n, i, lang)
    end
    if found.kind == "" and chars[i].is_digit() then
        found = Token { kind: "number", stop: number_end(chars, n, i) }
    end
    if found.kind == "" then
        found = word_token(chars, n, i, lang, previous)
    end
    if found.kind != "" then
        return found
    end
    Token { kind: if is_blank(chars[i]) then "" else "punct" end, stop: i + 1 }
end

fun colour_with(lang: Lang, code: string) -> string
    let chars = code.chars()
    let n = chars.len()
    let parts: array<string> = []
    let previous = ""
    let i = 0
    while i < n do
        let t = next_token(chars, n, i, lang, previous)
        let text = chars.slice(i, t.stop).join("")
        parts.push(if t.kind == "" then text else span(t.kind, text) end)
        if is_word_start(chars[i]) then
            previous = text
        elseif t.kind != "" then
            previous = ""
        end
        i = t.stop
    end
    parts.join("")
end

--" The lines of a diff: added and removed ones in colour, the `@@` and file lines marked, the rest as it is. --"
fun colour_diff_text(code: string) -> string
    let out: array<string> = []
    for line in code.split("\n") do
        let kind = if line.starts_with("+++") or line.starts_with("---") then "decl"
        elseif line.starts_with("@@") then "control"
        elseif line.starts_with("+") then "add"
        elseif line.starts_with("-") then "del"
        else "" end
        out.push(if kind == "" then escape(line) else span(kind, line) end)
    end
    out.join("\n")
end

--" Whether the language of a code block has a colouring here. --"
fun supports(language: string) -> bool
    language.lower() == "diff" or LANGS.has(language.lower())
end

--" The code coloured as `language`, which must be `supports`ed. --"
fun colour_code(language: string, code: string) -> string
    let name = language.lower()
    if name == "diff" then colour_diff_text(code) else colour_with(LANGS[name] ?? BASH, code) end
end

export supports, colour_code
