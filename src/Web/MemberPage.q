import "@std/web/session.q" as sessions
import Docs from "../Docs/Docs.q"
import Security from "../Auth/Security.q"
import Account from "../Docs/Models.q"
import "./SecondStep.q" as second
import security_data from "./SecurityView.q"
import Views from "./Views.q"
import base_shell from "./Viewer.q"
import form_of from "./Support.q"

struct FormData
    public login: string
    public error: string
    public has_error: bool
    public csrf: string
    public open: bool
end

--" Accounts of the public site: anyone may sign up (unless it is closed) and sign in; only the staff gets the "Admin" button. --"
struct MemberPage
    docs: Docs
    views: Views
    security: Security
    signup_open: bool
end

impl MemberPage
    public fun new(docs: Docs, views: Views, security: Security, signup_open: bool) -> MemberPage
        MemberPage { docs: docs, views: views, security: security, signup_open: signup_open }
    end

    fun show(self, req: Request, name: string, title: string, login: string, error: string, status: int) -> Response
        let data = FormData { login: login, error: error, has_error: error != "", csrf: sessions.session_of(req).csrf_field(), open: self.signup_open }
        self.views.public_page(name, base_shell(self.docs, req, self.signup_open, title), Json.of(data)).with_status(status)
    end

    fun signed_in(self, req: Request) -> bool
        sessions.session_of(req).get("uid") != none
    end

    public fun login_form(self, req: Request) -> Response
        if self.signed_in(req) then
            return Response.redirect("/")
        end
        self.show(req, "public_login", "Connexion", "", "", 200)
    end

    public fun login(self, req: Request) -> Response
        let form = form_of(req)
        let login = form["login"] ?? ""
        let account = self.docs.authenticate(login, form["password"] ?? "")
        if account == none then
            return self.show(req, "public_login", "Connexion", login, "Identifiant ou mot de passe incorrect.", 401)
        end
        let session = sessions.session_of(req)
        if account.totp_enabled then
            second.begin(session, account.id)
            return Response.redirect("/account/login/otp")
        end
        session.regenerate()
        session.set("uid", "{account.id}")
        self.docs.store.log(account.id, "account.login", "account", account.id, "Connexion de {account.login}", Json.object({}))
        Response.redirect("/")
    end

    --" The second step of the sign-in: a code of the authenticator application, or a recovery code. --"
    public fun otp_form(self, req: Request) -> Response
        if second.waiting(sessions.session_of(req)) == none then
            return Response.redirect("/account/login")
        end
        self.show(req, "public_login_otp", "Code de vérification", "", "", 200)
    end

    public fun otp(self, req: Request) -> Response
        let session = sessions.session_of(req)
        let id = second.waiting(session)
        if id == none then
            return self.show(req, "public_login", "Connexion", "", "La connexion a expiré : recommence.", 401)
        end
        if not self.security.verify(id, form_of(req)["code"] ?? "") then
            if second.miss(session) then
                return self.show(req, "public_login", "Connexion", "", "Trop d'essais : recommence avec ton mot de passe.", 401)
            end
            return self.show(req, "public_login_otp", "Code de vérification", "", "Ce code n'est pas bon.", 401)
        end
        second.forget(session)
        session.regenerate()
        session.set("uid", "{id}")
        let account = self.docs.store.account(id)
        self.docs.store.log(id, "account.login", "account", id, "Connexion de {if account == none then "" else account.login end}", Json.object({}))
        Response.redirect("/")
    end

    -- Second factor of the account

    fun me(self, req: Request) -> Account?
        let held = sessions.session_of(req).get("uid")
        let id = if held == none then none else held.to_int() end
        if id == none then none else self.docs.store.account(id) end
    end

    fun security_view(self, req: Request, account: Account, codes: array<string>, message: string, status: int) -> Response
        let data = security_data(self.security, account, codes, sessions.session_of(req).csrf_field())
        let shell = base_shell(self.docs, req, self.signup_open, "Sécurité")
        shell["flash"] = Json.string(message)
        shell["has_flash"] = Json.of(message != "")
        self.views.public_page("public_security", shell, Json.of(data)).with_status(status)
    end

    public fun security(self, req: Request) -> Response
        let account = self.me(req)
        if account == none then
            return Response.redirect("/account/login")
        end
        self.security_view(req, account, [], "", 200)
    end

    --" One action of the security page: `action` is `restart`, `confirm`, `codes` or `disable`. --"
    public fun security_action(self, req: Request, action: string) -> Response
        let account = self.me(req)
        if account == none then
            return Response.redirect("/account/login")
        end
        let code = form_of(req)["code"] ?? ""
        if action == "restart" then
            let done = self.security.restart(account)
            return self.security_view(req, self.me(req) ?? account, [], if done.is_err() then done.unwrap_err() else "" end, 200)
        end
        if action == "confirm" then
            let done = self.security.confirm(account, code)
            if done.is_err() then
                return self.security_view(req, account, [], done.unwrap_err(), 422)
            end
            return self.security_view(req, self.me(req) ?? account, done.unwrap(), "", 200)
        end
        if action == "codes" then
            let done = self.security.renew_codes(account, code)
            if done.is_err() then
                return self.security_view(req, account, [], done.unwrap_err(), 422)
            end
            return self.security_view(req, account, done.unwrap(), "", 200)
        end
        let done = self.security.disable(account, code)
        if done.is_err() then
            return self.security_view(req, account, [], done.unwrap_err(), 422)
        end
        Response.redirect("/account/security")
    end

    public fun register_form(self, req: Request) -> Response
        if self.signed_in(req) then
            return Response.redirect("/")
        end
        self.show(req, "public_register", "Inscription", "", "", 200)
    end

    public fun register(self, req: Request) -> Response
        if not self.signup_open then
            return self.show(req, "public_register", "Inscription", "", "Les inscriptions sont fermées.", 403)
        end
        let form = form_of(req)
        let login = form["login"] ?? ""
        if form["password"] != form["password2"] then
            return self.show(req, "public_register", "Inscription", login, "Les deux mots de passe sont différents.", 422)
        end
        let made = self.docs.create_account(login, form["password"] ?? "", "member", none)
        if made.is_err() then
            return self.show(req, "public_register", "Inscription", login, made.unwrap_err(), 422)
        end
        let session = sessions.session_of(req)
        session.regenerate()
        session.set("uid", "{made.unwrap()}")
        Response.redirect("/")
    end

    public fun logout(self, req: Request) -> Response
        let session = sessions.session_of(req)
        session.clear()
        session.regenerate()
        Response.redirect("/")
    end
end

export MemberPage
