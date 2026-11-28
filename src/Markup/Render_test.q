import describe, it, expect, finish from "@test"
import render_page from "./Render.q"

fun test_suite()
    describe("render_page", fun()
        it("colours qlang code and leaves other languages escaped", fun()
            let doc = render_page("# Guide\n\n```qlang\nlet a = 1\n```\n\n```text\na < b\n```")
            expect(doc.title).to_be("Guide")
            expect(doc.html.contains("<span class=\"tk-decl\">let</span>")).to_be(true)
            expect(doc.html.contains("a &lt; b")).to_be(true)
        end)

        it("colours the languages it knows", fun()
            let doc = render_page("```sql\nselect 1\n```\n\n```python\ndef f(): pass\n```")
            expect(doc.html.contains("<span class=\"tk-control\">select</span>")).to_be(true)
            expect(doc.html.contains("<span class=\"tk-decl\">def</span>")).to_be(true)
        end)
    end)

    describe("diff blocks", fun()
        it("colour the code of a diff-<language> block and keep the markers", fun()
            let doc = render_page("```diff-qlang\n@@ -1 +1 @@\n-let a = 1\n+let a = 2\n print(a)\n```")
            expect(doc.html.contains("class=\"language-diff-qlang\"")).to_be(true)
            expect(doc.html.contains("-<span class=\"tk-decl\">let</span>")).to_be(true)
            expect(doc.html.contains("+<span class=\"tk-decl\">let</span>")).to_be(true)
            expect(doc.html.contains("@@ -1 +1 @@")).to_be(true)
        end)
    end)

    describe("alerts", fun()
        it("turns [!INFO], [!SUCCESS], [!WARNING] and [!DANGER] into alert boxes and leaves other quotes alone", fun()
            let doc = render_page("> [!INFO]\n> a\n\n> [!success]\n> b\n\n> [!WARNING]\n> c\n\n> [!DANGER]\n> d\n\n> plain\n\n```\n> [!INFO]\n```")
            for kind in ["note", "tip", "warning", "caution"] do
                expect(doc.html.contains("markdown-alert-" + kind)).to_be(true)
            end
            expect(doc.html.contains("<blockquote>")).to_be(true)
            expect(doc.html.contains("<p class=\"markdown-alert-title\"></p>")).to_be(true)
            expect(doc.html.contains(">Warning</p>")).to_be(false)
            expect(doc.html.contains("[!INFO]")).to_be(true)
        end)

        it("keeps the title an alert gives itself, in any case", fun()
            let doc = render_page("> [!info] Mon *titre*\n> a\n\n> [!DANGER] Stop\n> b")
            expect(doc.html.contains("<p class=\"markdown-alert-title\">Mon <em>titre</em></p>")).to_be(true)
            expect(doc.html.contains("markdown-alert-caution")).to_be(true)
            expect(doc.html.contains("<p class=\"markdown-alert-title\">Stop</p>")).to_be(true)
        end)

        it("folds an alert with - (closed) or + (open) and still translates the default title", fun()
            let doc = render_page("> [!WARNING]- Détails\n> a\n\n> [!SUCCESS]+\n> b\n\n> [!INFO]-\n> c")
            expect(doc.html.contains("<details class=\"markdown-alert markdown-alert-warning\">")).to_be(true)
            expect(doc.html.contains("<summary class=\"markdown-alert-title\">Détails</summary>")).to_be(true)
            expect(doc.html.contains("<details class=\"markdown-alert markdown-alert-tip\" open>")).to_be(true)
            expect(doc.html.contains("<summary class=\"markdown-alert-title\"></summary>")).to_be(true)
            expect(doc.html.contains(">Note</summary>")).to_be(false)
        end)

        it("does not read an alert in a code block or when the word sticks to the mark", fun()
            let doc = render_page("```\n> [!INFO] Titre\n```\n\n> [!INFO]x\n> a")
            expect(doc.html.contains("markdown-alert")).to_be(false)
        end)
    end)

    finish()
end
