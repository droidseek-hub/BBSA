// Sign in with a member number or phone number plus password.
// The member's sign-in email is resolved on the server so it is never exposed.
import { admin, anon, authEmail, cors, findMember, json } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const { identifier, password } = await req.json().catch(() => ({}));
  if (!identifier || !password) return json({ ok: false, code: "missing" }, 400);

  const db = admin();
  const member = await findMember(db, String(identifier));
  const email = member ? await authEmail(db, member.user_id) : null;
  if (!email) return json({ ok: false, code: "invalid" }, 401);

  const { data, error } = await anon().auth.signInWithPassword({ email, password });
  if (error || !data.session) return json({ ok: false, code: "invalid" }, 401);

  return json({
    ok: true,
    access_token: data.session.access_token,
    refresh_token: data.session.refresh_token,
    session: data.session,
  });
});
