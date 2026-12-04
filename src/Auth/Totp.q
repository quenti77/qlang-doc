--" One-time passwords of the RFC 6238 (TOTP, what Google Authenticator, 1Password or Aegis compute), written here because the
standard library has HMAC-SHA-256 only: the standard asks for HMAC-SHA-1 (RFC 2104 on top of `Hash.sha1_bytes`), and a
secret is given to people in Base32 (RFC 4648). The six digits, the 30 second step and the SHA-1 are what every
authenticator application expects: they are not choices. --"

let ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
let STEP_SECONDS = 30
let DIGITS = 6

--" 2 to the power `n` (n from 0 to 40). --"
fun pow2(n: int) -> int
    let out = 1
    for i in 0..n do
        out *= 2
    end
    out
end

--" The bitwise XOR of two bytes (qlang has no bit operators). --"
fun xor_byte(a: int, b: int) -> int
    let out = 0
    let weight = 1
    let x = a
    let y = b
    for i in 0..8 do
        if x mod 2 != y mod 2 then
            out += weight
        end
        x = x // 2
        y = y // 2
        weight *= 2
    end
    out
end

fun sha1_raw(data: bytes) -> bytes
    Hex.decode_bytes(Hash.sha1_bytes(data)) ?? bytes.empty()
end

--" HMAC-SHA-1 (RFC 2104): the 20 bytes of the signature of `message` with `key`. --"
fun hmac_sha1(key: bytes, message: bytes) -> bytes
    let block = 64
    let padded = (if key.len() > block then sha1_raw(key) else key end).to_array()
    while padded.len() < block do
        padded[] = 0
    end
    let inner_key = bytes.from_array(padded.map(fun(b: int) -> int xor_byte(b, 54) end)) ?? bytes.empty()
    let outer_key = bytes.from_array(padded.map(fun(b: int) -> int xor_byte(b, 92) end)) ?? bytes.empty()
    sha1_raw(outer_key.concat(sha1_raw(inner_key.concat(message))))
end

--" The 8 bytes, most significant first, of a counter. --"
fun counter_bytes(n: int) -> bytes
    let out: array<int> = [0, 0, 0, 0, 0, 0, 0, 0]
    let rest = n
    for i in 0..8 do
        out[7 - i] = rest mod 256
        rest = rest // 256
    end
    bytes.from_array(out) ?? bytes.empty()
end

--" The HOTP code of the RFC 4226 for a counter: six digits, with the zeros in front. --"
fun hotp(secret: bytes, counter: int) -> string
    let mac = hmac_sha1(secret, counter_bytes(counter)).to_array()
    let offset = mac[19] mod 16
    let value = (mac[offset] mod 128) * 16777216 + mac[offset + 1] * 65536 + mac[offset + 2] * 256 + mac[offset + 3]
    let code = "{value mod 1000000}"
    while code.len() < DIGITS do
        code = "0" + code
    end
    code
end

--" The number of the 30 second step that holds this time (in milliseconds since 1970). --"
fun step_of(now_ms: int) -> int
    now_ms // 1000 // STEP_SECONDS
end

--" The code that an application shows at this time. --"
fun code_at(secret: bytes, now_ms: int) -> string
    hotp(secret, step_of(now_ms))
end

--" Does `code` belong to the step now, the one before or the one after (clocks differ a little)? The answer is the number
of the step that matched, or none. A step at or below `after` is refused: a code cannot be used twice, and an old one
cannot come back. --"
fun check(secret: bytes, code: string, now_ms: int, after: int) -> int?
    let given = code.replace(" ", "")
    if given.len() != DIGITS then
        return none
    end
    let now = step_of(now_ms)
    let found: int? = none
    for n in (now - 1)..(now + 2) do
        let same = Crypto.equal(given, hotp(secret, n))
        if same and n > after and found == none then
            found = n
        end
    end
    found
end

--" A secret in Base32, without padding, in capital letters. --"
fun base32_encode(data: bytes) -> string
    let out = ""
    let buffer = 0
    let bits = 0
    for b in data.to_array() do
        buffer = buffer * 256 + b
        bits += 8
        while bits >= 5 do
            let weight = pow2(bits - 5)
            let index = buffer // weight
            out += ALPHABET.substring(index, index + 1)
            buffer = buffer mod weight
            bits -= 5
        end
    end
    if bits > 0 then
        let index = buffer * pow2(5 - bits)
        out += ALPHABET.substring(index, index + 1)
    end
    out
end

--" The bytes of a Base32 text (spaces, dashes, `=` and the case are ignored), or none when a character does not belong. --"
fun base32_decode(text: string) -> bytes?
    let clean = text.upper().replace(" ", "").replace("-", "").replace("=", "")
    let out: array<int> = []
    let buffer = 0
    let bits = 0
    for i in 0..clean.len() do
        let value = ALPHABET.index_of(clean.substring(i, i + 1))
        if value == none then
            return none
        end
        buffer = buffer * 32 + value
        bits += 5
        if bits >= 8 then
            let weight = pow2(bits - 8)
            out[] = buffer // weight
            buffer = buffer mod weight
            bits -= 8
        end
    end
    bytes.from_array(out)
end

--" A new secret: 20 random bytes (160 bits, the size that the RFC advises for SHA-1). --"
fun new_secret() -> bytes
    Crypto.random_bytes(20).unwrap()
end

--" The address that an authenticator application reads (`otpauth://`): `issuer` and `account` tell the accounts apart. --"
fun otpauth_uri(secret: bytes, issuer: string, account: string) -> string
    "otpauth://totp/{Url.encode(issuer)}:{Url.encode(account)}?secret={base32_encode(secret)}&issuer={Url.encode(issuer)}&algorithm=SHA1&digits=6&period=30"
end

export hmac_sha1, hotp, code_at, check, step_of, base32_encode, base32_decode, new_secret, otpauth_uri, xor_byte
