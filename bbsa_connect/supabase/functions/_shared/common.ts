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

/** Find a member by member number (BBSA-0001) or phone number. */
export async function findMember(db: SupabaseClient, identifier: string) {
  const id = identifier.trim();
  const digits = id.replace(/\D/g, "");
  const isPhone = /^[+\d][\d\s-]+$/.test(id) && digits.length >= 9;
  const query = db.from("members").select("id, user_id, member_no, email");
  const { data } = isPhone
    ? await query.eq("phone", digits.startsWith("6") ? digits.slice(1) : digits).maybeSingle()
    : await query.ilike("member_no", id).maybeSingle();
  return data;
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
