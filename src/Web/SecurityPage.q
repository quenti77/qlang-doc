import "@std/web/app.q" as web
import Docs from "../Docs/Docs.q"
import Security from "../Auth/Security.q"
import Account from "../Docs/Models.q"
import Views from "./Views.q"
import SecurityData, security_data from "./SecurityView.q"
import render, session_of, uid_of, ok, fail, form_of from "./Support.q"

--" The second factor of whoever is signed in to the panel: set it up (an administrator must), renew the recovery codes, turn it
off (not for an administrator). --"
#[web.Controller("/admin/security")]
#[web.Guard("auth")]
struct SecurityPage
    docs: Docs
    views: Views
    security: Security
end

impl SecurityPage
    fun me(self, req: Request) -> Account
        self.docs.store.account(uid_of(req) ?? 0).unwrap()
    end

    fun show(self, req: Request, codes: array<string>) -> Response
        let data = security_data(self.security, self.me(req), codes, session_of(req).csrf_field())
        render(self.docs, self.views, req, "security", "Sécurité", "security", Json.of(data))
    end

    #[web.Get("")]
    public fun page(self, req: Request) -> Response
        self.show(req, [])
    end

    #[web.Post("/restart")]
    public fun restart(self, req: Request) -> Response
        let done = self.security.restart(self.me(req))
        if done.is_err() then fail(req, done.unwrap_err()) end
        Response.redirect("/admin/security")
    end

    #[web.Post("/confirm")]
    public fun confirm(self, req: Request) -> Response
        let done = self.security.confirm(self.me(req), form_of(req)["code"] ?? "")
        if done.is_err() then
            fail(req, done.unwrap_err())
            return Response.redirect("/admin/security")
        end
        ok(req, "Double authentification activée. Note tes codes de secours : ils ne seront plus affichés.")
        self.show(req, done.unwrap())
    end

    #[web.Post("/codes")]
    public fun codes(self, req: Request) -> Response
        let done = self.security.renew_codes(self.me(req), form_of(req)["code"] ?? "")
        if done.is_err() then
            fail(req, done.unwrap_err())
            return Response.redirect("/admin/security")
        end
        ok(req, "Nouveaux codes de secours : les anciens ne marchent plus.")
        self.show(req, done.unwrap())
    end

    #[web.Post("/disable")]
    public fun disable(self, req: Request) -> Response
        let done = self.security.disable(self.me(req), form_of(req)["code"] ?? "")
        if done.is_err() then fail(req, done.unwrap_err()) else ok(req, "Double authentification désactivée.") end
        Response.redirect("/admin/security")
    end
end
