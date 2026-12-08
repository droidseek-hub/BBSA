import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

export function admin(): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false } },
  );
}

export function anon(): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { auth: { persistSession: false } },
  );
}

/** Client acting as the calling user (RLS applies). */
export function asUser(req: Request): SupabaseClient {
  return createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    {
      auth: { persistSession: false },
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    },
  );
}

/**
 * Find a sign-in account by number or phone: an officer or person
 * (BBSA-0001 or phone) or, failing that, a club (BBSA-K001 or its first
 * contact's phone). Returns the auth user id under `user_id`.
 */
export async function findMember(db: SupabaseClient, identifier: string) {
  const id = identifier.trim();
  const digits = id.replace(/\D/g, "");
  const isPhone = /^[+\d][\d\s-]+$/.test(id) && digits.length >= 9;
  const phone = digits.startsWith("6") ? digits.slice(1) : digits;
  // ILIKE keeps numbers case-insensitive; escape its wildcards (% and _).
  const pattern = id.replace(/[\\%_]/g, "\\$&");
  const query = db.from("members").select("id, user_id, member_no, email");
  const { data } = isPhone
    ? await query.eq("phone", phone).maybeSingle()
    : await query.ilike("member_no", pattern).maybeSingle();
  if (data) return data;
  const clubs = db.from("clubs").select("id, user_id, club_no");
  const { data: club } = isPhone
    ? await clubs.eq("contact1_phone", phone).maybeSingle()
    : await clubs.ilike("club_no", pattern).maybeSingle();
  return club;
}

/** Malaysian phone to digits only, without the leading 6 of +60. */
export function phoneDigits(v: unknown): string {
  const d = String(v ?? "").replace(/\D/g, "");
  return d.startsWith("6") ? d.slice(1) : d;
}

export async function authEmail(db: SupabaseClient, userId: string | null) {
  if (!userId) return null;
  const { data } = await db.auth.admin.getUserById(userId);
  return data.user?.email ?? null;
}

export function maskEmail(email: string): string {
  const [name, domain] = email.split("@");
  const shown = name.slice(0, 2);
  return `${shown}${"*".repeat(Math.max(1, name.length - 2))}@${domain}`;
}
