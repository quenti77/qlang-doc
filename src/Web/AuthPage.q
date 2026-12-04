import "@std/web/app.q" as web
import "@std/web/session.q" as sessions
import Docs from "../Docs/Docs.q"
import Security from "../Auth/Security.q"
import "./SecondStep.q" as second
import Views from "./Views.q"
import ok, fail, form_of from "./Support.q"

struct LoginData
    public login: string
    public csrf: string
end

struct OtpData
    public csrf: string
end

--" Signing in and out of the panel. --"
#[web.Controller("/admin")]
struct AuthPage
    docs: Docs
    views: Views
    security: Security
end

impl AuthPage
    #[web.Get("/login")]
    public fun form(self, req: Request) -> Response
        let session = sessions.session_of(req)
        if session.get("uid") != none then
            return Response.redirect("/admin")
        end
        let data = LoginData { login: session.old("login") ?? "", csrf: session.csrf_field() }
        self.views.page("login", "Connexion", Json.of(data), session, "", "", false)
    end

    #[web.Post("/login")]
    public fun sign_in(self, req: Request) -> Response
        let session = sessions.session_of(req)
        let form = form_of(req)
        let login = form["login"] ?? ""
        let account = self.docs.authenticate(login, form["password"] ?? "")
        if account == none then
            session.flash_input({ "login": login })
            fail(req, "Identifiant ou mot de passe incorrect.")
            return Response.redirect("/admin/login")
        end
        if account.totp_enabled then
            second.begin(session, account.id)
            return Response.redirect("/admin/login/otp")
        end
        session.regenerate()
        session.set("uid", "{account.id}")
        self.docs.store.log(account.id, "account.login", "account", account.id, "Connexion de {account.login}", Json.object({}))
        Response.redirect("/admin")
    end

    --" The second step: the code of the authenticator application, or a recovery code. --"
    #[web.Get("/login/otp")]
    public fun otp_form(self, req: Request) -> Response
        let session = sessions.session_of(req)
        if second.waiting(session) == none then
            return Response.redirect("/admin/login")
        end
        self.views.page("login_otp", "Connexion", Json.of(OtpData { csrf: session.csrf_field() }), session, "", "", false)
    end

    #[web.Post("/login/otp")]
    public fun otp(self, req: Request) -> Response
        let session = sessions.session_of(req)
        let id = second.waiting(session)
        if id == none then
            fail(req, "La connexion a expiré : recommence.")
            return Response.redirect("/admin/login")
        end
        if not self.security.verify(id, form_of(req)["code"] ?? "") then
            if second.miss(session) then
                fail(req, "Trop d'essais : recommence avec ton mot de passe.")
                return Response.redirect("/admin/login")
            end
            fail(req, "Ce code n'est pas bon.")
            return Response.redirect("/admin/login/otp")
        end
        second.forget(session)
        session.regenerate()
        session.set("uid", "{id}")
        let account = self.docs.store.account(id)
        self.docs.store.log(id, "account.login", "account", id, "Connexion de {if account == none then "" else account.login end}", Json.object({}))
        Response.redirect("/admin")
    end

    #[web.Post("/logout")]
    public fun sign_out(self, req: Request) -> Response
        let session = sessions.session_of(req)
        session.clear()
        session.regenerate()
        ok(req, "Tu es déconnecté.")
        Response.redirect("/admin/login")
    end
end
