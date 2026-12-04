import xor_byte from "./Totp.q"

--" A secret that rests in the database: sealed with a key that lives in the environment, so that a copy of the database
alone gives no second factor. The secret (at most 32 bytes) is xored with a stream that HMAC-SHA-256 draws from the key
and a nonce, and an HMAC tag over the nonce and the sealed bytes tells a changed value. What is stored is
`base64(nonce 16 bytes + sealed secret + tag 32 bytes)`. --"

fun stream(key: bytes, nonce: bytes) -> array<int>
    Hash.hmac_sha256_raw(key, "doc-totp-stream".to_bytes().concat(nonce)).to_array()
end

fun tag(key: bytes, nonce: bytes, sealed: bytes) -> bytes
    Hash.hmac_sha256_raw(key, "doc-totp-tag".to_bytes().concat(nonce).concat(sealed))
end

--" Seals a secret of 32 bytes or fewer. --"
fun seal(key: string, secret: bytes) -> string
    let k = key.to_bytes()
    let nonce = Crypto.random_bytes(16).unwrap()
    let drawn = stream(k, nonce)
    let plain = secret.to_array()
    let sealed: array<int> = []
    for i in 0..plain.len() do
        sealed[] = xor_byte(plain[i], drawn[i])
    end
    let sealed_bytes = bytes.from_array(sealed) ?? bytes.empty()
    nonce.concat(sealed_bytes).concat(tag(k, nonce, sealed_bytes)).base64()
end

--" The secret that `seal` made, or none when the text is not one of ours, was changed, or was sealed with another key. --"
fun open(key: string, stored: string) -> bytes?
    let all = Base64.decode_bytes(stored)
    if all == none or all.len() < 49 or all.len() > 80 then
        return none
    end
    let k = key.to_bytes()
    let nonce = all.slice(0, 16)
    let sealed_bytes = all.slice(16, all.len() - 32)
    if not Crypto.equal_bytes(all.slice(all.len() - 32, all.len()), tag(k, nonce, sealed_bytes)) then
        return none
    end
    let drawn = stream(k, nonce)
    let sealed = sealed_bytes.to_array()
    let plain: array<int> = []
    for i in 0..sealed.len() do
        plain[] = xor_byte(sealed[i], drawn[i])
    end
    bytes.from_array(plain)
end

export seal, open
