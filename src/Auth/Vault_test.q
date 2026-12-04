import describe, it, expect, finish from "@test"
import seal, open from "./Vault.q"
import new_secret from "./Totp.q"

let KEY = "a key of at least thirty-two characters"

fun test_suite()
    describe("the vault", fun()
        it("gives back what it sealed", fun()
            let secret = new_secret()
            expect(open(KEY, seal(KEY, secret))).to_be(secret)
        end)

        it("does not keep the secret in clear, and seals twice differently", fun()
            let secret = new_secret()
            let a = seal(KEY, secret)
            let b = seal(KEY, secret)
            expect(a == b).to_be(false)
            expect(a.contains(Base64.encode_bytes(secret))).to_be(false)
        end)

        it("refuses another key, a changed text and garbage", fun()
            let secret = new_secret()
            let sealed = seal(KEY, secret)
            expect(open("another key of at least thirty-two chars", sealed)).to_be(none)
            let changed = (if sealed.starts_with("A") then "B" else "A" end) + sealed.substring(1, sealed.len())
            expect(open(KEY, changed)).to_be(none)
            expect(open(KEY, "")).to_be(none)
            expect(open(KEY, "not base64 at all !!")).to_be(none)
        end)
    end)

    finish()
end
