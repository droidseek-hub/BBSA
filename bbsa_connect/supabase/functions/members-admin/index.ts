// Create a member account from the app (admin screens).
//
//   POST { action: "create", full_name, phone, email, gender, category,
//          role, expires_on, password }
//
// Committee members may create ordinary members; only admins may create
// officials, committee members or other admins. The sign-in account and the
// member row are created together; the member number is the next BBSA-xxxx.
import { admin, asUser, cors, json } from "../_shared/common.ts";

const ROLES = ["member", "official", "committee", "admin"];

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const body = await req.json().catch(() => ({}));
  const db = admin();

  const { data: auth } = await asUser(req).auth.getUser();
  if (!auth.user) return json({ ok: false, code: "not_authorized" }, 401);
  const { data: me } = await db.from("members").select("role").eq("user_id", auth.user.id).single();
  if (!me || !["committee", "admin"].includes(me.role)) {
    return json({ ok: false, code: "not_authorized" }, 403);
  }
  if (body.action !== "create") return json({ ok: false, code: "unknown_action" }, 400);

  const fullName = String(body.full_name ?? "").trim();
  const phone = String(body.phone ?? "").replace(/\D/g, "");
  const email = String(body.email ?? "").trim().toLowerCase();
  const gender = body.gender === "W" ? "W" : "L";
  const role = ROLES.includes(body.role) ? body.role : "member";
  const password = String(body.password ?? "");
  const expires = /^\d{4}-\d{2}-\d{2}$/.test(String(body.expires_on ?? "")) ? body.expires_on : null;

  if (role !== "member" && me.role !== "admin") return json({ ok: false, code: "not_authorized" }, 403);
  if (!fullName || phone.length < 9 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    return json({ ok: false, code: "invalid_input" }, 400);
  }
  if (password.length < 8) return json({ ok: false, code: "weak_password" }, 400);

  const { data: dup } = await db.from("members").select("id").eq("phone", phone).maybeSingle();
  if (dup) return json({ ok: false, code: "phone_taken" }, 409);

  const { data: created, error: authErr } = await db.auth.admin.createUser({
    email, password, email_confirm: true,
  });
  if (authErr || !created.user) {
    const taken = /already|registered|exists/i.test(authErr?.message ?? "");
    return json({ ok: false, code: taken ? "email_taken" : "create_failed" }, taken ? 409 : 500);
  }

  const { data: no } = await db.rpc("next_member_no");
  const { data: member, error } = await db.from("members").insert({
    user_id: created.user.id,
    member_no: no,
    full_name: fullName,
    phone,
    email,
    gender,
    category: String(body.category ?? "").trim() || "Ahli Biasa",
    role,
    expires_on: expires,
  }).select("member_no, full_name, role").single();

  if (error || !member) {
    await db.auth.admin.deleteUser(created.user.id); // keep account and member in step
    return json({ ok: false, code: "create_failed" }, 500);
  }
  return json({ ok: true, ...member });
});
