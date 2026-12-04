import describe, it, expect, finish from "@test"
import hmac_sha1, hotp, code_at, check, base32_encode, base32_decode, new_secret, otpauth_uri, xor_byte from "./Totp.q"

--" The secret of the test vectors of the RFCs: the twenty characters 12345678901234567890. --"
fun rfc_secret() -> bytes
    "12345678901234567890".to_bytes()
end

fun test_suite()
    describe("xor", fun()
        it("combines the bits of two bytes", fun()
            expect(xor_byte(0, 0)).to_be(0)
            expect(xor_byte(255, 0)).to_be(255)
            expect(xor_byte(255, 255)).to_be(0)
            expect(xor_byte(54, 92)).to_be(106)
            expect(xor_byte(170, 85)).to_be(255)
        end)
    end)

    describe("HMAC-SHA-1", fun()
        it("matches the test cases of the RFC 2202", fun()
            let key1 = bytes.from_array([11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11, 11]).unwrap()
            expect(hmac_sha1(key1, "Hi There".to_bytes()).hex()).to_be("b617318655057264e28bc0b6fb378c8ef146be00")
            expect(hmac_sha1("Jefe".to_bytes(), "what do ya want for nothing?".to_bytes()).hex()).to_be("effcdf6ae5eb2fa2d27416d5f184df9c259a7c79")
        end)

        it("hashes a key longer than a block first", fun()
            let fill: array<int> = []
            for i in 0..80 do
                fill[] = 170
            end
            let key = bytes.from_array(fill).unwrap()
            expect(hmac_sha1(key, "Test Using Larger Than Block-Size Key - Hash Key First".to_bytes()).hex()).to_be("aa4ae5e15272d00e95705637ce8a3b55ed402112")
        end)
    end)

    describe("HOTP", fun()
        it("gives the ten codes of the RFC 4226", fun()
            let expected = ["755224", "287082", "359152", "969429", "338314", "254676", "287922", "162583", "399871", "520489"]
            for i in 0..10 do
                expect(hotp(rfc_secret(), i)).to_be(expected[i])
            end
        end)
    end)

    describe("TOTP", fun()
        it("gives the codes of the RFC 6238 (SHA-1, the last six digits)", fun()
            expect(code_at(rfc_secret(), 59000)).to_be("287082")
            expect(code_at(rfc_secret(), 1111111109000)).to_be("081804")
            expect(code_at(rfc_secret(), 1111111111000)).to_be("050471")
            expect(code_at(rfc_secret(), 1234567890000)).to_be("005924")
            expect(code_at(rfc_secret(), 2000000000000)).to_be("279037")
        end)

        it("accepts the step before and after, and nothing farther", fun()
            let now = 1234567890000
            let current = 1234567890 // 30
            expect(check(rfc_secret(), "005924", now, 0)).to_be(current)
            expect(check(rfc_secret(), hotp(rfc_secret(), current - 1), now, 0)).to_be(current - 1)
            expect(check(rfc_secret(), hotp(rfc_secret(), current + 1), now, 0)).to_be(current + 1)
            expect(check(rfc_secret(), hotp(rfc_secret(), current - 2), now, 0)).to_be(none)
            expect(check(rfc_secret(), hotp(rfc_secret(), current + 2), now, 0)).to_be(none)
        end)

        it("refuses a step that was already used, and a wrong or badly written code", fun()
            let now = 1234567890000
            let current = 1234567890 // 30
            expect(check(rfc_secret(), "005924", now, current)).to_be(none)
            expect(check(rfc_secret(), "005924", now, current - 1)).to_be(current)
            expect(check(rfc_secret(), "000000", now, 0)).to_be(none)
            expect(check(rfc_secret(), "5924", now, 0)).to_be(none)
            expect(check(rfc_secret(), "00592412", now, 0)).to_be(none)
            expect(check(rfc_secret(), "", now, 0)).to_be(none)
            expect(check(rfc_secret(), "005 924", now, 0)).to_be(current)
        end)
    end)

    describe("Base32", fun()
        it("matches the vectors of the RFC 4648", fun()
            expect(base32_encode("".to_bytes())).to_be("")
            expect(base32_encode("f".to_bytes())).to_be("MY")
            expect(base32_encode("fo".to_bytes())).to_be("MZXQ")
            expect(base32_encode("foo".to_bytes())).to_be("MZXW6")
            expect(base32_encode("foob".to_bytes())).to_be("MZXW6YQ")
            expect(base32_encode("fooba".to_bytes())).to_be("MZXW6YTB")
            expect(base32_encode("foobar".to_bytes())).to_be("MZXW6YTBOI")
            expect(base32_encode(rfc_secret())).to_be("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")
        end)

        it("reads it back, whatever the case, the spaces and the padding", fun()
            expect(base32_decode("MZXW6YTBOI======").unwrap().to_string()).to_be("foobar")
            expect(base32_decode("mzxw 6ytb-oi").unwrap().to_string()).to_be("foobar")
            expect(base32_decode("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ").unwrap()).to_be(rfc_secret())
        end)

        it("refuses a character that is not in the alphabet", fun()
            expect(base32_decode("MZXW6YTB01")).to_be(none)
            expect(base32_decode("MZXW!")).to_be(none)
        end)

        it("round-trips a new secret", fun()
            let secret = new_secret()
            expect(secret.len()).to_be(20)
            expect(base32_decode(base32_encode(secret)).unwrap()).to_be(secret)
        end)
    end)

    describe("the address for the application", fun()
        it("carries the secret, the issuer and the account", fun()
            let uri = otpauth_uri(rfc_secret(), "qlang doc", "boss@site")
            expect(uri).to_be("otpauth://totp/qlang%20doc:boss%40site?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=qlang%20doc&algorithm=SHA1&digits=6&period=30")
        end)
    end)

    finish()
end
