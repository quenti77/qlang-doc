import Security, Setup from "../Auth/Security.q"
import Account from "../Docs/Models.q"

--" What the security page shows: the state of the second factor, the secret to type in while it is being set up, and the
recovery codes right after they were made (they are shown once). --"
struct SecurityData
    public enabled: bool
    public required: bool
    public can_disable: bool
    public has_setup: bool
    public secret: string
    public uri: string
    public has_codes: bool
    public codes: array<string>
    public left: int
    public csrf: string
end

fun security_data(security: Security, account: Account, codes: array<string>, csrf: string) -> SecurityData
    let made = if account.totp_enabled then none else security.setup(account) end
    let setup: Setup? = if made == none or made.is_err() then none else made.unwrap() end
    SecurityData {
        enabled: account.totp_enabled,
        required: account.role == "admin",
        can_disable: account.totp_enabled and account.role != "admin",
        has_setup: setup != none,
        secret: if setup == none then "" else setup.secret end,
        uri: if setup == none then "" else setup.uri end,
        has_codes: not codes.is_empty(),
        codes: codes,
        left: if account.totp_enabled then security.codes_left(account.id) else 0 end,
        csrf: csrf,
    }
end

export SecurityData, security_data
