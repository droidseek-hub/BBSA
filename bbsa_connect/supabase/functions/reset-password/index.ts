// Identity check for "Lupa kata laluan?": the member or club gives their
// member, club or phone number plus the last 4 digits of their phone (for a
// club, either contact's phone); a reset link is then
// sent to the email on their account. Limited to 5 requests per account per
// hour, however its number or phone is typed (code too_many).
import { admin, anon, authEmail, cors, findMember, json, maskEmail } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const { identifier, phone_last4 } = await req.json().catch(() => ({}));
  if (!identifier || !/^\d{4}$/.test(String(phone_last4 ?? ""))) {
    return json({ ok: false, code: "missing" }, 400);
  }

  const db = admin();

  // At most 5 requests per account per hour, so the 4 phone digits cannot be
  // guessed by trying all 10,000 and nobody can flood a mailbox. The request is
  // recorded before counting, so requests sent together are all counted.
  const member = await findMember(db, String(identifier));
  const key = member?.id ?? String(identifier).trim().toLowerCase().replace(/\s+/g, "");
  const { data: attempt, error: limitErr } = await db.from("reset_attempts")
    .insert({ key }).select("at").single();
  if (limitErr) return json({ ok: false, code: "send_failed" }, 500);
  const since = new Date(Date.now() - 60 * 60 * 1000).toISOString();
  const { count } = await db.from("reset_attempts").select("key", { count: "exact", head: true })
    .eq("key", key).gte("at", since);
  if ((count ?? 6) > 5) {
    // A refused request does not extend the wait.
    await db.from("reset_attempts").delete().eq("key", key).eq("at", attempt.at);
    return json({ ok: false, code: "too_many" }, 429);
  }
  await db.from("reset_attempts").delete().lt("at", new Date(Date.now() - 86400000).toISOString());

  if (!member) return json({ ok: false, code: "not_verified" }, 400);

  // A club (v0.4) is checked against either contact's phone.
  const phones: string[] = [];
  if ("club_no" in member) {
    const { data: c } = await db.from("clubs")
      .select("contact1_phone, contact2_phone").eq("id", member.id).single();
    if (c) phones.push(c.contact1_phone, c.contact2_phone);
  } else {
    const { data: m } = await db.from("members").select("phone").eq("id", member.id).single();
    if (m) phones.push(m.phone);
  }
  const ok = phones.some((p) => p && String(p).replace(/\D/g, "").endsWith(String(phone_last4)));
  if (!ok) return json({ ok: false, code: "not_verified" }, 400);

  const email = await authEmail(db, member.user_id);
  if (!email) return json({ ok: false, code: "no_account" }, 400);

  const redirectTo = Deno.env.get("RESET_REDIRECT_URL") ?? "my.bbsa.bbsaconnect://reset";
  const { error } = await anon().auth.resetPasswordForEmail(email, { redirectTo });
  if (error) return json({ ok: false, code: "send_failed" }, 500);

  return json({ ok: true, email: maskEmail(email) });
});
