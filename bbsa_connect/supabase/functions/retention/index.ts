// Daily retention job (v0.4), called by pg_cron through pg_net.
//
//   POST, header x-cron-secret: <CRON_SECRET>
//   -> { ok, albums_deleted, files_deleted, ids_cleared, receipts_deleted,
//        complaints_deleted, orphan_files_deleted, unused_files_deleted, failed_albums,
//        failed_receipts, failed_complaints, failed_buckets }
//   ok is false when any album, receipt, aduan or file could not be removed (listed).
//
// Deletes gallery albums (rows and storage files) 1 year after the event, and
// clears players' ID numbers and teams' payment receipts (v0.6.1) 30 days after
// the tournament ends, aduan (v0.7) 1 year after they were closed (Selesai), and files that nothing
// points to (v0.7.2) after 7 days.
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

  // Receipts whose tournament was deleted (v0.7.1; kept a day, like aduan files).
  const { data: lost, error: lostErr } = await db.rpc("orphan_entry_receipts");
  if (lostErr) failedReceipts.push("orphan_entry_receipts");
  else if ((lost as string[] | null)?.length) {
    const { data: removed, error: rmErr } = await db.storage.from("entry_receipts").remove(lost as string[]);
    if (rmErr) failedReceipts.push("orphan_entry_receipts");
    else receiptsDeleted += removed?.length ?? 0;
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

  // Aduan closed more than a year ago: files first, then the row (replies cascade).
  let complaintsDeleted = 0;
  const failedComplaints: string[] = [];
  const { data: complaints, error: cErr } = await db.rpc("expired_complaints");
  if (cErr) failedComplaints.push("expired_complaints");
  for (const c of (complaints ?? []) as { complaint_id: string; paths: string[] | null }[]) {
    const paths = c.paths ?? [];
    if (paths.length) {
      const { error: rmErr } = await db.storage.from("complaint_files").remove(paths);
      if (rmErr) { failedComplaints.push(c.complaint_id); continue; } // next run retries
    }
    const { error: delErr } = await db.from("complaints").delete().eq("id", c.complaint_id);
    if (delErr) failedComplaints.push(c.complaint_id); else complaintsDeleted++;
  }

  // Evidence files whose aduan was deleted (kept a day, so a fresh upload is never lost).
  let orphanFilesDeleted = 0;
  const { data: orphans, error: oErr } = await db.rpc("orphan_complaint_files");
  if (oErr) failedComplaints.push("orphan_complaint_files");
  else if ((orphans as string[] | null)?.length) {
    const { data: removed, error: rmErr } = await db.storage.from("complaint_files").remove(orphans as string[]);
    if (rmErr) failedComplaints.push("orphan_complaint_files");
    else orphanFilesDeleted = removed?.length ?? 0;
  }

  // Files left by a lost connection or an unsaved form, in the other buckets (v0.7.2).
  let unusedFilesDeleted = 0;
  const failedBuckets: string[] = [];
  const { data: unused, error: uErr } = await db.rpc("unused_files");
  if (uErr) failedBuckets.push("unused_files");
  for (const u of (unused ?? []) as { bucket: string; paths: string[] }[]) {
    const { data: removed, error: rmErr } = await db.storage.from(u.bucket).remove(u.paths);
    if (rmErr) failedBuckets.push(u.bucket); // next run retries
    else unusedFilesDeleted += removed?.length ?? 0;
  }

  return json({
    ok: failed.length === 0 && failedReceipts.length === 0 && failedComplaints.length === 0 &&
      failedBuckets.length === 0,
    albums_deleted: albumsDeleted,
    files_deleted: filesDeleted,
    ids_cleared: cleared ?? 0,
    receipts_deleted: receiptsDeleted,
    failed_albums: failed,
    complaints_deleted: complaintsDeleted,
    orphan_files_deleted: orphanFilesDeleted,
    unused_files_deleted: unusedFilesDeleted,
    failed_receipts: failedReceipts,
    failed_complaints: failedComplaints,
    failed_buckets: failedBuckets,
  });
});
