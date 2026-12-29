import { Hono } from "hono";
import { z } from "zod";
import { session } from "../auth/middleware";
import { ApiError } from "../lib/errors";
import { body } from "../lib/validate";
import type { ApiEnv } from "../types";

export const backups = new Hono<ApiEnv>();
backups.use("*", session);
backups.get("/", async (c) => {
  const result = await c.env.DB.prepare(
    "SELECT id,archive,parts,completed FROM snapshots WHERE owner=? AND completed IS NOT NULL ORDER BY completed DESC,rowid DESC LIMIT 3",
  )
    .bind(c.var.device.user_id)
    .all();
  return c.json({ items: result.results });
});
backups.post("/", async (c) => {
  const { archive, parts } = await body(
    c,
    z.object({ archive: z.string().uuid(), parts: z.number().int().min(1).max(16) }),
  );
  const id = crypto.randomUUID(),
    owner = c.var.device.user_id,
    db = c.env.DB;
  await db.batch([
    db.prepare("DELETE FROM snapshots WHERE owner=? AND completed IS NULL").bind(owner),
    db
      .prepare("INSERT INTO snapshots(owner,id,archive,parts,created) VALUES(?,?,?,?,?)")
      .bind(owner, id, archive, parts, Date.now()),
  ]);
  return c.json({ id });
});
backups.put("/:id/:part", async (c) => {
  const { data } = await body(
    c,
    z
      .object({
        data: z
          .string()
          .min(40)
          .max(500000)
          .regex(/^[A-Za-z0-9+/]+=*$/),
      })
      .strict(),
  );
  const part = Number(c.req.param("part")),
    id = c.req.param("id"),
    owner = c.var.device.user_id;
  if (!Number.isInteger(part) || part < 0) throw new ApiError("invalid_request", 400);
  const r = await c.env.DB.prepare(
    "INSERT OR REPLACE INTO chunks SELECT owner,id,?,? FROM snapshots WHERE owner=? AND id=? AND completed IS NULL AND parts>?",
  )
    .bind(part, data, owner, id, part)
    .run();
  if (!r.meta.changes) throw new ApiError("not_found", 404);
  return c.json({ ok: true });
});
backups.post("/:id/finish", async (c) => {
  const id = c.req.param("id"),
    owner = c.var.device.user_id,
    db = c.env.DB;
  const [r] = await db.batch([
    db
      .prepare(
        "UPDATE snapshots SET completed=? WHERE owner=? AND id=? AND completed IS NULL AND parts=(SELECT COUNT(*) FROM chunks WHERE owner=? AND id=?)",
      )
      .bind(Date.now(), owner, id, owner, id),
    db
      .prepare(
        "DELETE FROM snapshots WHERE owner=? AND completed IS NOT NULL AND id NOT IN (SELECT id FROM snapshots WHERE owner=? AND completed IS NOT NULL ORDER BY completed DESC,rowid DESC LIMIT 3)",
      )
      .bind(owner, owner),
  ]);
  if (!r?.meta.changes) throw new ApiError("invalid_request", 400);
  return c.json({ ok: true });
});
backups.get("/:id/:part", async (c) => {
  const row = await c.env.DB.prepare(
    "SELECT data FROM chunks JOIN snapshots USING(owner,id) WHERE owner=? AND id=? AND part=? AND completed IS NOT NULL",
  )
    .bind(c.var.device.user_id, c.req.param("id"), c.req.param("part"))
    .first();
  if (!row) throw new ApiError("not_found", 404);
  return c.json(row);
});
