import describe, it, expect, finish from "@test"
import Security from "./Security.q"
import code_at, base32_decode from "./Totp.q"
import fresh_docs from "../Docs/TestSupport.q"
import Account from "../Docs/Models.q"

let KEY = "a key of at least thirty-two characters"

struct Case
    public security: Security
    public id: int
    public secret: string
end

fun case_with(role: string) -> Case
    let docs = fresh_docs()
    let id = docs.create_account("quentin", "a long enough password", role, none).unwrap()
    Case { security: Security.new(docs.store, KEY), id: id, secret: "" }
end

fun account_of(c: Case) -> Account
    c.security.store.account(c.id).unwrap()
end

--" The code of the application, `later` steps from now (a step already used is refused, so each check takes a later one). --"
fun code_for(secret_text: string, later: int) -> string
    code_at(base32_decode(secret_text).unwrap(), time.now() + later * 30000)
end

fun enabled_case(role: string) -> Case
    let c = case_with(role)
    let setup = c.security.setup(account_of(c)).unwrap()
    c.security.confirm(account_of(c), code_for(setup.secret, 0)).unwrap()
    Case { security: c.security, id: c.id, secret: setup.secret }
end

fun test_suite()
    describe("the second factor", fun()
        it("asks an administrator to set it up, and nobody else", fun()
            expect(c_must("admin")).to_be(true)
            expect(c_must("editor")).to_be(false)
            expect(c_must("member")).to_be(false)
        end)

        it("shows the same secret until it is confirmed, sealed in the database", fun()
            let c = case_with("admin")
            let a = c.security.setup(account_of(c)).unwrap()
            let b = c.security.setup(account_of(c)).unwrap()
            expect(a.secret).to_be(b.secret)
            expect(a.uri.contains("otpauth://totp/qlang%20doc:quentin?secret=")).to_be(true)
            expect(account_of(c).totp_secret.contains(a.secret.replace(" ", ""))).to_be(false)
            expect(account_of(c).totp_enabled).to_be(false)
            let other = c.security.restart(account_of(c)).unwrap()
            expect(other.secret == a.secret).to_be(false)
        end)

        it("turns on with a good code, and gives ten recovery codes", fun()
            let c = case_with("admin")
            let setup = c.security.setup(account_of(c)).unwrap()
            expect(c.security.confirm(account_of(c), "000000").is_err()).to_be(true)
            expect(account_of(c).totp_enabled).to_be(false)
            let codes = c.security.confirm(account_of(c), code_for(setup.secret, 0)).unwrap()
            expect(codes.len()).to_be(10)
            expect(account_of(c).totp_enabled).to_be(true)
            expect(c.security.codes_left(c.id)).to_be(10)
            expect(c.security.must_set_up(account_of(c))).to_be(false)
            expect(c.security.setup(account_of(c)).is_err()).to_be(true)
        end)

        it("accepts a code of the application once, and not an old one", fun()
            let c = case_with("editor")
            let setup = c.security.setup(account_of(c)).unwrap()
            c.security.confirm(account_of(c), code_for(setup.secret, 0)).unwrap()
            let next = code_for(setup.secret, 1)
            expect(c.security.verify(c.id, next)).to_be(true)
            expect(c.security.verify(c.id, next)).to_be(false)
            expect(c.security.verify(c.id, code_for(setup.secret, 0))).to_be(false)
            expect(c.security.verify(c.id, "123456")).to_be(false)
            expect(c.security.verify(c.id, "")).to_be(false)
        end)

        it("accepts a recovery code once, whatever its writing", fun()
            let c = case_with("editor")
            let setup = c.security.setup(account_of(c)).unwrap()
            let codes = c.security.confirm(account_of(c), code_for(setup.secret, 0)).unwrap()
            expect(c.security.verify(c.id, codes[0].upper())).to_be(true)
            expect(c.security.verify(c.id, codes[0])).to_be(false)
            expect(c.security.verify(c.id, codes[1].replace("-", " "))).to_be(true)
            expect(c.security.codes_left(c.id)).to_be(8)
            expect(c.security.verify(c.id, "0000000000")).to_be(false)
        end)

        it("asks for nothing while it is not on", fun()
            let c = case_with("editor")
            expect(c.security.verify(c.id, "123456")).to_be(false)
            let setup = c.security.setup(account_of(c)).unwrap()
            expect(c.security.verify(c.id, code_for(setup.secret, 0))).to_be(false)
        end)

        it("lets an editor turn it off with a code, never an administrator", fun()
            let editor = enabled_case("editor")
            expect(editor.security.disable(account_of(editor), "000000").is_err()).to_be(true)
            expect(account_of(editor).totp_enabled).to_be(true)
            expect(editor.security.disable(account_of(editor), code_for(editor.secret, 1)).is_ok()).to_be(true)
            expect(account_of(editor).totp_enabled).to_be(false)
            let boss = enabled_case("admin")
            expect(boss.security.disable(account_of(boss), code_for(boss.secret, 1)).is_err()).to_be(true)
            expect(account_of(boss).totp_enabled).to_be(true)
        end)

        it("renews the recovery codes, and the old ones stop", fun()
            let c = case_with("editor")
            let setup = c.security.setup(account_of(c)).unwrap()
            let old = c.security.confirm(account_of(c), code_for(setup.secret, 0)).unwrap()
            let fresh = c.security.renew_codes(account_of(c), code_for(setup.secret, 1)).unwrap()
            expect(fresh.len()).to_be(10)
            expect(c.security.verify(c.id, old[0])).to_be(false)
            expect(c.security.verify(c.id, fresh[0])).to_be(true)
        end)

        it("is cleared by an administrator, with a line in the audit log", fun()
            let c = enabled_case("editor")
            expect(c.security.reset(c.id, none).is_ok()).to_be(true)
            let account = account_of(c)
            expect(account.totp_enabled).to_be(false)
            expect(account.totp_secret).to_be("")
            expect(c.security.codes_left(c.id)).to_be(0)
            expect(c.security.reset(99999, none).is_err()).to_be(true)
        end)
    end)

    finish()
end

fun c_must(role: string) -> bool
    let c = case_with(role)
    c.security.must_set_up(account_of(c))
end
