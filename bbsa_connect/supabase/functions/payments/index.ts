// Membership fee payments.
//
//   POST { action: "create" }                       -> start a payment (member)
//   POST { action: "status", payment_id }           -> current status (member)
//   POST { action: "webhook", provider_ref, paid, secret } -> gateway callback
//   POST { action: "sandbox_complete", payment_id, outcome } -> sandbox only
//
// PAYMENT_PROVIDER=sandbox (default) simulates the gateway so every outcome
// can be tested; never use it live, members could mark their own fee paid.
// PAYMENT_PROVIDER=disabled turns online payment off (the live setting until a
// gateway is connected). Connect BBSA's chosen gateway (e.g. ToyyibPay, Billplz) in
// createCheckout() and point its callback at action "webhook".
import { admin, asUser, cors, json } from "../_shared/common.ts";

const provider = Deno.env.get("PAYMENT_PROVIDER") ?? "sandbox";

async function createCheckout(paymentId: string, amount: number) {
  if (provider === "sandbox") {
    return { provider_ref: `SBX-${paymentId}`, checkout_url: null };
  }
  throw new Error(`Payment provider "${provider}" is not configured`);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const body = await req.json().catch(() => ({}));
  const db = admin();

  if (body.action === "webhook") {
    // Refuse every callback while no secret is configured (an unset secret must not match a missing one).
    const secret = Deno.env.get("PAYMENT_WEBHOOK_SECRET");
    if (!secret || typeof body.secret !== "string" || body.secret !== secret) {
      return json({ ok: false, code: "forbidden" }, 403);
    }
    const { data } = await db.rpc("confirm_payment", {
      p_provider_ref: body.provider_ref,
      p_success: body.paid === true,
    });
    return json(data);
  }

  // Every other action needs a signed-in member.
  const { data: auth } = await asUser(req).auth.getUser();
  if (!auth.user) return json({ ok: false, code: "unauthorized" }, 401);
  const { data: member } = await db.from("members").select("id")
    .eq("user_id", auth.user.id).single();
  if (!member) return json({ ok: false, code: "not_member" }, 403);

  // PAYMENT_PROVIDER=disabled: no gateway chosen yet, so refuse new payments
  // (members pay the committee directly, and it records them in the dashboard).
  if (provider === "disabled" && (body.action === "create" || body.action === "sandbox_complete")) {
    return json({ ok: false, code: "payments_disabled" }, 503);
  }

  if (body.action === "create") {
    const { data: fee } = await db.from("fee_settings").select("annual_fee").single();
    const amount = Number(fee?.annual_fee ?? 50);
    const { data: pay, error } = await db.from("payments")
      .insert({ member_id: member.id, amount, provider }).select("id").single();
    if (error || !pay) return json({ ok: false, code: "create_failed" }, 500);
    const checkout = await createCheckout(pay.id, amount);
    await db.from("payments").update({ provider_ref: checkout.provider_ref }).eq("id", pay.id);
    return json({ ok: true, payment_id: pay.id, amount, sandbox: provider === "sandbox",
                  checkout_url: checkout.checkout_url });
  }

  if (body.action === "status" || body.action === "sandbox_complete") {
    const { data: pay } = await db.from("payments").select("id, status, provider_ref, member_id")
      .eq("id", body.payment_id).single();
    if (!pay || pay.member_id !== member.id) return json({ ok: false, code: "not_found" }, 404);

    if (body.action === "sandbox_complete") {
      if (provider !== "sandbox") return json({ ok: false, code: "forbidden" }, 403);
      // "pending" leaves the payment unconfirmed, like a gateway that has not called back yet.
      if (body.outcome === "success" || body.outcome === "failed") {
        await db.rpc("confirm_payment", {
          p_provider_ref: pay.provider_ref,
          p_success: body.outcome === "success",
        });
      }
    }
    const { data: now } = await db.from("payments").select("status, covers_until")
      .eq("id", pay.id).single();
    return json({ ok: true, status: now?.status, covers_until: now?.covers_until });
  }

  return json({ ok: false, code: "unknown_action" }, 400);
});
