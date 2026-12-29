import { expect, it } from "vitest";
import { signed, signUp } from "./helpers";

it("isolates uploads, rejects missing chunks, locks finished data and retains three", async () => {
  const a = (await signUp()).session,
    b = (await signUp()).session;
  const base = "/v1/backups";
  const ids = [];
  for (let i = 0; i < 4; i++) {
    const { id } = (await (
      await signed(a, base, { method: "POST", body: { parts: 1, archive: crypto.randomUUID() } })
    ).json()) as { id: string };
    ids.push(id);
    const path = base + "/" + id;
    const write = { method: "PUT", body: { data: "A".repeat(100000) } };
    expect((await signed(a, path + "/finish", { method: "POST" })).status).toBe(400);
    expect((await signed(b, path + "/0", write)).status).toBe(404);
    expect((await signed(a, path + "/0", write)).status).toBe(200);
    expect((await signed(a, path + "/0")).status).toBe(404);
    expect((await signed(a, path + "/finish", { method: "POST" })).status).toBe(200);
    expect((await signed(a, path + "/0", write)).status).toBe(404);
    expect((await signed(b, path + "/0")).status).toBe(404);
    expect(await (await signed(a, path + "/0")).json()).toEqual(write.body);
  }
  expect((await signed(a, base + "/" + ids[0] + "/0")).status).toBe(404);
  expect(await (await signed(a, base)).json()).toMatchObject({
    items: ids
      .slice(1)
      .reverse()
      .map((id) => ({ id })),
  });
});
