import "@std/web/session.q" as sessions

let WAIT_MS = 300000
let MAX_TRIES = 5

--" Between the password and the code: the session holds who gave the right password, for five minutes and five tries. It is
not a sign-in yet: `uid` is only set once the code is good. --"
fun begin(session: sessions.Session, id: int)
    session.set("otp_uid", "{id}")
    session.set("otp_at", "{time.now()}")
    session.set("otp_tries", "0")
end

fun forget(session: sessions.Session)
    session.remove("otp_uid")
    session.remove("otp_at")
    session.remove("otp_tries")
end

--" The account that waits for its code, or none when nobody does or the time is over. --"
fun waiting(session: sessions.Session) -> int?
    let held = session.get("otp_uid")
    let at = session.get("otp_at")
    if held == none or at == none then
        return none
    end
    let started = at.to_int()
    if started == none or time.now() - started > WAIT_MS then
        forget(session)
        return none
    end
    held.to_int()
end

--" One more wrong code. True when it was the last try: the person starts again with the password. --"
fun miss(session: sessions.Session) -> bool
    let tries = (session.get("otp_tries") ?? "0").to_int() ?? 0
    if tries + 1 >= MAX_TRIES then
        forget(session)
        return true
    end
    session.set("otp_tries", "{tries + 1}")
    false
end

export begin, forget, waiting, miss
