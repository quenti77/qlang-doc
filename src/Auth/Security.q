import Store from "../Docs/Store.q"
import Account from "../Docs/Models.q"
import "./Totp.q" as totp
import "./Vault.q" as vault

let RECOVERY_CODES = 10

--" What a person types into the authenticator application: the secret by groups of four, and the address that a QR code would carry. --"
struct Setup
    public secret: string
    public uri: string
end

--" The second factor of the accounts: a code from an authenticator application (TOTP), or one of ten recovery codes, each
usable once. An administrator must have it, the other accounts may. The secret rests sealed with `key`. --"
struct Security
    public store: Store
    public key: string
end

fun groups_of_four(text: string) -> string
    let parts: array<string> = []
    let i = 0
    while i < text.len() do
        parts[] = text.substring(i, i + 4)
        i += 4
    end
    parts.join(" ")
end

--" `7F3A9-C21B0` and `7f3a9c21b0` are the same code. --"
fun clean_code(text: string) -> string
    text.trim().lower().replace(" ", "").replace("-", "")
end

fun is_digits(text: string) -> bool
    text.len() > 0 and text.to_int() != none and not text.contains("-") and not text.contains("+")
end

impl Security
    public fun new(store: Store, key: string) -> Security
        Security { store: store, key: key }
    end

    --" Must this account set the second factor up before it does anything else? (administrators) --"
    public fun must_set_up(self, account: Account) -> bool
        account.role == "admin" and not account.totp_enabled
    end

    fun fresh(self, id: int) -> bytes
        let secret = totp.new_secret()
        self.store.totp_begin(id, vault.seal(self.key, secret))
        secret
    end

    --" What to show while the second factor is being set up: the secret that waits for its first code (kept, so that a reload shows
    the same one), or a new one. --"
    public fun setup(self, account: Account) -> Result<Setup, string>
        if account.totp_enabled then
            return Err("La double authentification est déjà active.")
        end
        let kept = if account.totp_secret == "" then none else vault.open(self.key, account.totp_secret) end
        let secret = kept ?? self.fresh(account.id)
        Ok(Setup { secret: groups_of_four(totp.base32_encode(secret)), uri: totp.otpauth_uri(secret, "qlang doc", account.login) })
    end

    --" A new secret instead of the one that waits for its first code. --"
    public fun restart(self, account: Account) -> Result<Setup, string>
        if account.totp_enabled then
            return Err("La double authentification est déjà active.")
        end
        self.fresh(account.id)
        let fresh_account = self.store.account(account.id)
        if fresh_account == none then
            return Err("Compte introuvable.")
        end
        self.setup(fresh_account)
    end

    fun new_recovery_codes(self, id: int) -> array<string>
        let codes: array<string> = []
        let hashes: array<string> = []
        for i in 0..RECOVERY_CODES do
            let raw = Crypto.random_bytes(5).unwrap().hex()
            codes[] = raw.substring(0, 5) + "-" + raw.substring(5, 10)
            hashes[] = Hash.sha256(raw)
        end
        self.store.recovery_replace(id, hashes)
        codes
    end

    --" Turns the second factor on when the first code is right. The answer is the recovery codes, to show once. --"
    public fun confirm(self, account: Account, code: string) -> Result<array<string>, string>
        if account.totp_enabled then
            return Err("La double authentification est déjà active.")
        end
        let secret = if account.totp_secret == "" then none else vault.open(self.key, account.totp_secret) end
        if secret == none then
            return Err("Génère d'abord un secret.")
        end
        let matched = totp.check(secret, code, time.now(), 0)
        if matched == none then
            return Err("Ce code n'est pas bon. Vérifie l'heure du téléphone et réessaie.")
        end
        self.store.totp_enable(account.id, matched)
        let codes = self.new_recovery_codes(account.id)
        self.store.log(account.id, "account.totp_enable", "account", account.id, "Double authentification activée", Json.object({}))
        Ok(codes)
    end

    --" Is this a good second factor for this account: a code of the application (it cannot be used twice), or a recovery code
    (it is used up)? --"
    public fun verify(self, id: int, input: string) -> bool
        let account = self.store.account(id)
        if account == none or not account.totp_enabled then
            return false
        end
        let given = clean_code(input)
        if is_digits(given) then
            let secret = vault.open(self.key, account.totp_secret)
            if secret == none then
                return false
            end
            let matched = totp.check(secret, given, time.now(), account.totp_step)
            return matched != none and self.store.totp_use_step(id, matched)
        end
        if given.len() != 10 then
            return false
        end
        let used = self.store.recovery_use(id, Hash.sha256(given))
        if used then
            self.store.log(id, "account.recovery_code", "account", id, "Code de secours utilisé", Json.object({}))
        end
        used
    end

    --" Turns the second factor off (never for an administrator), when the code is right. --"
    public fun disable(self, account: Account, code: string) -> Result<bool, string>
        if account.role == "admin" then
            return Err("Un administrateur doit garder la double authentification.")
        end
        if not self.verify(account.id, code) then
            return Err("Ce code n'est pas bon.")
        end
        self.store.totp_clear(account.id)
        self.store.log(account.id, "account.totp_disable", "account", account.id, "Double authentification désactivée", Json.object({}))
        Ok(true)
    end

    --" New recovery codes (the old ones stop working), when the code is right. --"
    public fun renew_codes(self, account: Account, code: string) -> Result<array<string>, string>
        if not account.totp_enabled or not self.verify(account.id, code) then
            return Err("Ce code n'est pas bon.")
        end
        let codes = self.new_recovery_codes(account.id)
        self.store.log(account.id, "account.recovery_renew", "account", account.id, "Codes de secours renouvelés", Json.object({}))
        Ok(codes)
    end

    --" An administrator clears the second factor of an account that lost its phone and its codes. --"
    public fun reset(self, id: int, actor: int?) -> Result<bool, string>
        let account = self.store.account(id)
        if account == none then
            return Err("Compte introuvable.")
        end
        self.store.totp_clear(id)
        self.store.log(actor, "account.totp_reset", "account", id, "Double authentification de {account.login} réinitialisée", Json.object({}))
        Ok(true)
    end

    public fun codes_left(self, id: int) -> int
        self.store.recovery_left(id)
    end
end

export Security, Setup
