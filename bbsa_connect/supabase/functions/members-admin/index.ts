// Member accounts for the admin screens (committee and admins only).
//
//   POST { action: "create", full_name, phone, email, gender, category,
//          role, position?, expires_on, password }
//   POST { action: "approve_application", application_id, category?, expires_on? }
//   POST { action: "reject_application", application_id, note? }
//
// Permissions (see AGENTS.md): "create" needs members.create, plus
// positions.assign for any role other than member or any position (admin
// only by admins). A position other than ajk that is already held returns
// 409 position_taken with the holder; move it on the Jawatan screen instead;
// approving or rejecting an application needs applications.review. The
// sign-in account and the member row are created together; the member
// number is the next BBSA-xxxx.
// Approving an application creates the account without a password and emails
// the applicant a link to set one. Contract: supabase/REGISTRATION_API.md.
import { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { admin, anon, asUser, cors, json } from "../_shared/common.ts";

const ROLES = ["member", "official", "committee", "admin"];
const POSITIONS = [
  "pengerusi", "timbalan_pengerusi", "setiausaha", "penolong_setiausaha",
  "bendahari", "penolong_bendahari", "pemeriksa_kira_kira", "ajk",
];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

type NewAccount = {
  fullName: string;
  phone: string;
  email: string;
  gender: "L" | "W";
  category: string;
  role: string;
  position?: string | null;
  expires: string | null;
  password?: string; // omitted: the member sets it from the emailed link
};

type Created =
  | { ok: true; member: { id: string; member_no: string; full_name: string; role: string; position: string | null } }
  | { ok: false; code: string; status: number; holder?: string };

/** Creates the sign-in account and the member row together (or neither). */
async function createAccount(db: SupabaseClient, a: NewAccount): Promise<Created> {
  const { data: dup } = await db.from("members").select("id").eq("phone", a.phone).maybeSingle();
  if (dup) return { ok: false, code: "phone_taken", status: 409 };
  if (a.position && a.position !== "ajk") {
    const { data: held } = await db.from("members").select("member_no").eq("position", a.position).maybeSingle();
    if (held) return { ok: false, code: "position_taken", status: 409, holder: held.member_no };
  }

  const { data: created, error: authErr } = await db.auth.admin.createUser({
    email: a.email,
    email_confirm: true,
    ...(a.password ? { password: a.password } : {}),
  });
  if (authErr || !created.user) {
    const taken = /already|registered|exists/i.test(authErr?.message ?? "");
    return taken
      ? { ok: false, code: "email_taken", status: 409 }
      : { ok: false, code: "create_failed", status: 500 };
  }

  const { data: no } = await db.rpc("next_member_no");
  const { data: member, error } = await db.from("members").insert({
    user_id: created.user.id,
    member_no: no,
    full_name: a.fullName,
    phone: a.phone,
    email: a.email,
    gender: a.gender,
    category: a.category,
    role: a.role,
    position: a.position ?? null,
    expires_on: a.expires,
  }).select("id, member_no, full_name, role, position").single();

  if (error || !member) {
    await db.auth.admin.deleteUser(created.user.id); // keep account and member in step
    if (error?.code === "23505" && /single_office/.test(error.message)) {
      return { ok: false, code: "position_taken", status: 409 };
    }
    return { ok: false, code: "create_failed", status: 500 };
  }
  return { ok: true, member };
}

// deno-lint-ignore no-explicit-any
type Body = Record<string, any>;
type Me = { id: string; role: string; perms: string[] };

const NEEDS: Record<string, string> = {
  create: "members.create",
  approve_application: "applications.review",
  reject_application: "applications.review",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const body: Body = await req.json().catch(() => ({}));
  const db = admin();

  const caller = asUser(req);
  const { data: auth } = await caller.auth.getUser();
  if (!auth.user) return json({ ok: false, code: "not_authorized" }, 401);
  const { data: row } = await db.from("members").select("id, role").eq("user_id", auth.user.id).single();
  const { data: perms } = await caller.rpc("my_perms");
  const me: Me | null = row ? { ...row, perms: (perms as string[] | null) ?? [] } : null;

  const needed = NEEDS[body.action as string];
  if (!needed) return json({ ok: false, code: "unknown_action" }, 400);
  if (!me || !me.perms.includes(needed)) return json({ ok: false, code: "not_authorized" }, 403);

  switch (body.action) {
    case "create":
      return create(db, me, body);
    case "approve_application":
      return approve(db, me, body);
    default:
      return reject(db, me, body);
  }
});

async function create(db: SupabaseClient, me: Me, body: Body) {
  const fullName = String(body.full_name ?? "").trim();
  const phone = String(body.phone ?? "").replace(/\D/g, "");
  const email = String(body.email ?? "").trim().toLowerCase();
  const role = ROLES.includes(body.role) ? body.role : "member";
  const password = String(body.password ?? "");
  const position = body.position == null || body.position === "" ? null : String(body.position);
  if (position && !POSITIONS.includes(position)) return json({ ok: false, code: "bad_position" }, 400);

  if ((role !== "member" || position) && !me.perms.includes("positions.assign")) {
    return json({ ok: false, code: "not_authorized" }, 403);
  }
  if (role === "admin" && me.role !== "admin") return json({ ok: false, code: "not_authorized" }, 403);
  if (!fullName || phone.length < 9 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    return json({ ok: false, code: "invalid_input" }, 400);
  }
  if (password.length < 8) return json({ ok: false, code: "weak_password" }, 400);

  const r = await createAccount(db, {
    fullName,
    phone,
    email,
    gender: body.gender === "W" ? "W" : "L",
    category: String(body.category ?? "").trim() || "Ahli Biasa",
    role,
    position,
    expires: DATE.test(String(body.expires_on ?? "")) ? body.expires_on : null,
    password,
  });
  if (!r.ok) return json({ ok: false, code: r.code, ...(r.holder ? { holder: r.holder } : {}) }, r.status);
  const { id: _id, ...member } = r.member;
  return json({ ok: true, ...member });
}

async function approve(db: SupabaseClient, me: Me, body: Body) {
  const appId = String(body.application_id ?? "");
  if (!UUID.test(appId)) return json({ ok: false, code: "invalid_input" }, 400);
  if (body.expires_on != null && !DATE.test(String(body.expires_on))) {
    return json({ ok: false, code: "invalid_input" }, 400);
  }

  // Claim the application first so two reviewers cannot both approve it.
  const { data: app } = await db.from("applications")
    .update({ status: "approved", reviewed_by: me.id, reviewed_at: new Date().toISOString() })
    .eq("id", appId).eq("status", "pending")
    .select("id, full_name, phone, email, gender, category").maybeSingle();
  if (!app) return notPending(db, appId);

  const r = await createAccount(db, {
    fullName: app.full_name,
    phone: app.phone,
    email: String(app.email).toLowerCase(),
    gender: app.gender,
    category: String(body.category ?? "").trim() || app.category || "Ahli Biasa",
    role: "member",
    expires: body.expires_on ?? null,
  });
  if (!r.ok) {
    // Put it back in the queue so it can be fixed and approved again.
    await db.from("applications")
      .update({ status: "pending", reviewed_by: null, reviewed_at: null })
      .eq("id", appId);
    return json({ ok: false, code: r.code }, r.status);
  }

  await db.from("applications").update({ member_id: r.member.id }).eq("id", appId);

  // The account has no password yet: email a link to set one.
  const redirectTo = Deno.env.get("RESET_REDIRECT_URL") ?? "my.bbsa.bbsaconnect://reset";
  const { error: mailErr } = await anon().auth.resetPasswordForEmail(String(app.email), { redirectTo });

  const { id: _id, ...member } = r.member;
  return json({ ok: true, application_id: appId, ...member, email_sent: !mailErr });
}

async function reject(db: SupabaseClient, me: Me, body: Body) {
  const appId = String(body.application_id ?? "");
  if (!UUID.test(appId)) return json({ ok: false, code: "invalid_input" }, 400);
  const note = String(body.note ?? "").trim().slice(0, 500) || null;

  const { data: app } = await db.from("applications")
    .update({ status: "rejected", review_note: note, reviewed_by: me.id, reviewed_at: new Date().toISOString() })
    .eq("id", appId).eq("status", "pending")
    .select("id, status, review_note").maybeSingle();
  if (!app) return notPending(db, appId);
  return json({ ok: true, application_id: app.id, status: app.status, review_note: app.review_note });
}

/** Explains why an application could not be claimed for review. */
async function notPending(db: SupabaseClient, appId: string) {
  const { data } = await db.from("applications").select("status").eq("id", appId).maybeSingle();
  if (!data) return json({ ok: false, code: "not_found" }, 404);
  return json({ ok: false, code: "not_pending", status: data.status }, 409);
}
