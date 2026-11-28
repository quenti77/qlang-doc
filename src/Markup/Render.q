import "@markdown/markdown.q" as markdown
import highlight from "./Highlight.q"
import supports, colour_code from "./Languages.q"

--" Code coloured by language: qlang and the languages of `Languages.q`, the rest is escaped. --"
fun colour(language: string, code: string) -> string
    if language == "qlang" or language == "q" then
        highlight(code)
    elseif supports(language) then
        colour_code(language, code)
    else
        markdown.escape(code)
    end
end

--" The code of a `diff-<language>` block: the `+`, `-` or space that starts each line stays as it is, the rest is coloured as `<language>`. The `@@` lines are left alone. --"
fun colour_diff(language: string, code: string) -> string
    let out: array<string> = []
    for line in code.split("\n") do
        let mark = if line.len() > 0 then line.substring(0, 1) else "" end
        if (mark == "+" or mark == "-" or mark == " ") and not line.starts_with("+++") and not line.starts_with("---") then
            out.push(markdown.escape(mark) + colour(language, line.substring(1, line.len())))
        else
            out.push(markdown.escape(line))
        end
    end
    out.join("\n")
end

--" The options of the site: fenced code is coloured when its language is known (qlang, shell, TOML, JSON, SQL, PHP, JavaScript, Python, diff), and only escaped otherwise. --"
fun site_options() -> markdown.Options
    let options = markdown.Options.plain()
    options.highlight = fun(language: string, code: string) -> string
        if language.starts_with("diff-") then colour_diff(language.substring(5, language.len()), code) else colour(language, code) end
    end
    options
end

--" The quotes that stand out are `> [!INFO]`, `> [!SUCCESS]`, `> [!WARNING]` and `> [!DANGER]` (the Markdown library knows them as note, tip, warning and caution), with a title of their own (`> [!INFO] Title`) and a fold mark (`> [!INFO]- Title` closed, `+` open). --"
let ALERTS = [["info", "NOTE"], ["success", "TIP"], ["warning", "WARNING"], ["danger", "CAUTION"]]

--" The name of the library for the alert that the line opens, and what follows `[!KIND]` (a fold mark and a title); empty when it opens none. --"
fun alert_start(line: string) -> array<string>
    let body = if line.starts_with(">") then line.substring(1, line.len()).trim() else "" end
    for pair in ALERTS do
        let mark = "[!" + pair[0] + "]"
        if body.len() >= mark.len() and body.substring(0, mark.len()).lower() == mark then
            return [pair[1], body.substring(mark.len(), body.len())]
        end
    end
    ["", ""]
end

--" `> [!INFO]` and the others become the `> [!NOTE]`… of the library, keeping the fold mark and the title that follow. --"
fun alert_markers(source: string) -> string
    let out: array<string> = []
    let fenced = false
    for line in source.split("\n") do
        if line.starts_with("```") then
            fenced = not fenced
        end
        let start = if fenced then ["", ""] else alert_start(line) end
        out.push(if start[0] == "" then line else "> [!" + start[0] + "]" + start[1] end)
    end
    out.join("\n")
end

--" The title of an alert that has none of its own comes from the stylesheet, in the language of the page: the library writes it in English. --"
fun alert_titles(html: string) -> string
    let out = html
    for pair in ALERTS do
        let name = pair[1].lower()
        let english = name.substring(0, 1).upper() + name.substring(1, name.len())
        out = out.replace("<p class=\"markdown-alert-title\">" + english + "</p>", "<p class=\"markdown-alert-title\"></p>")
        out = out.replace("<summary class=\"markdown-alert-title\">" + english + "</summary>", "<summary class=\"markdown-alert-title\"></summary>")
    end
    out
end

--" A Markdown text turned into HTML, with its title and its headings. --"
fun render_page(source: string) -> markdown.Document
    let doc = markdown.convert(alert_markers(source), site_options())
    doc.html = alert_titles(doc.html)
    doc
end

export render_page, site_options
