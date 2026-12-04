import Boot from "../src/App/Boot.q"
import Store from "../src/Docs/Store.q"
import Docs from "../src/Docs/Docs.q"
import Security from "../src/Auth/Security.q"

--" `qlang run tools/reset-totp.q -- LOGIN`: clears the second factor of an account, for the one who lost their application and
their recovery codes (an administrator does it from the Comptes page; this is for when none can). The person sets it up again at
the next sign-in, and an administrator has to. Safe to run again. --"
let boot = Boot.start()
let args = env.args()
if args.len() != 1 then
    panic("usage: qlang run tools/reset-totp.q -- LOGIN")
end
let docs = Docs.new(Store.new(boot.db))
let account = docs.store.account_by_login(args[0])
if account == none then
    panic("there is no account named {args[0]}")
end
let done = Security.new(docs.store, boot.config.totp_key).reset(account.id, none)
if done.is_err() then
    panic(done.unwrap_err())
end
print("the second factor of {args[0]} is cleared")
