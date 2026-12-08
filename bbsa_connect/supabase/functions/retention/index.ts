// Daily retention job (v0.4), called by pg_cron through pg_net.
//
//   POST, header x-cron-secret: <CRON_SECRET>
//   -> { ok, albums_deleted, files_deleted, ids_cleared }
//
// Deletes gallery albums (rows and storage files) 1 year after the event,
// and clears players' ID numbers 30 days after the tournament ends.
import { admin, cors, json } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) {
    return json({ ok: false, code: "not_authorized" }, 403);
  }
  const db = admin();

  const { data: albums, error } = await db.rpc("expired_albums");
  if (error) return json({ ok: false, code: "failed", step: "expired_albums" }, 500);

  let albumsDeleted = 0;
  let filesDeleted = 0;
  for (const a of (albums ?? []) as { album_id: string; paths: string[] | null }[]) {
    const paths = a.paths ?? [];
    if (paths.length) {
      const { data: removed, error: rmErr } = await db.storage.from("albums").remove(paths);
      if (rmErr) continue; // keep the album row so the next run retries
      filesDeleted += removed?.length ?? 0;
    }
    const { error: delErr } = await db.from("gallery_albums").delete().eq("id", a.album_id);
    if (!delErr) albumsDeleted++;
  }

  const { data: cleared, error: purgeErr } = await db.rpc("purge_player_ids");
  if (purgeErr) return json({ ok: false, code: "failed", step: "purge_player_ids" }, 500);

  return json({ ok: true, albums_deleted: albumsDeleted, files_deleted: filesDeleted, ids_cleared: cleared ?? 0 });
});
