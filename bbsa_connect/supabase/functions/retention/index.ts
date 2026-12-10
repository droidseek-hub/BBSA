// Daily retention job (v0.4), called by pg_cron through pg_net.
//
//   POST, header x-cron-secret: <CRON_SECRET>
//   -> { ok, albums_deleted, files_deleted, ids_cleared, receipts_deleted,
//        failed_albums, failed_receipts }
//   ok is false when any album or receipt could not be removed (listed).
//
// Deletes gallery albums (rows and storage files) 1 year after the event, and
// clears players' ID numbers and teams' payment receipts (v0.6.1) 30 days after
// the tournament ends.
import { admin, cors, json } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return json({ ok: false, code: "not_authorized" }, 403);
  }
  const db = admin();

  // IDs first, so a storage problem never keeps ID numbers past 30 days.
  const { data: cleared, error: purgeErr } = await db.rpc("purge_player_ids");
  if (purgeErr) return json({ ok: false, code: "failed", step: "purge_player_ids" }, 500);

  // Payment receipts 30 days after the tournament (files, then the link).
  let receiptsDeleted = 0;
  const failedReceipts: string[] = [];
  const { data: receipts, error: recErr } = await db.rpc("expired_entry_receipts");
  if (recErr) {
    return json({ ok: false, code: "failed", step: "expired_entry_receipts", ids_cleared: cleared ?? 0 }, 500);
  }
  const doneEntries: string[] = [];
  for (const r of (receipts ?? []) as { entry_id: string; paths: string[] | null }[]) {
    const paths = r.paths ?? [];
    if (paths.length) {
      const { data: removed, error: rmErr } = await db.storage.from("entry_receipts").remove(paths);
      if (rmErr) { failedReceipts.push(r.entry_id); continue; } // next run retries
      receiptsDeleted += removed?.length ?? 0;
    }
    doneEntries.push(r.entry_id);
  }
  if (doneEntries.length) {
    const { error: clrErr } = await db.rpc("clear_entry_receipts", { p_entry_ids: doneEntries });
    if (clrErr) failedReceipts.push(...doneEntries);
  }

  const { data: albums, error } = await db.rpc("expired_albums");
  if (error) {
    return json({ ok: false, code: "failed", step: "expired_albums", ids_cleared: cleared ?? 0 }, 500);
  }

  let albumsDeleted = 0;
  let filesDeleted = 0;
  const failed: string[] = [];
  for (const a of (albums ?? []) as { album_id: string; paths: string[] | null }[]) {
    const paths = a.paths ?? [];
    if (paths.length) {
      const { data: removed, error: rmErr } = await db.storage.from("albums").remove(paths);
      if (rmErr) { failed.push(a.album_id); continue; } // keep the row; next run retries
      filesDeleted += removed?.length ?? 0;
    }
    const { error: delErr } = await db.from("gallery_albums").delete().eq("id", a.album_id);
    if (delErr) failed.push(a.album_id); else albumsDeleted++;
  }

  return json({
    ok: failed.length === 0 && failedReceipts.length === 0,
    albums_deleted: albumsDeleted,
    files_deleted: filesDeleted,
    ids_cleared: cleared ?? 0,
    receipts_deleted: receiptsDeleted,
    failed_albums: failed,
    failed_receipts: failedReceipts,
  });
});
