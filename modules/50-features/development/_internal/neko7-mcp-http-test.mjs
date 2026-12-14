import assert from "node:assert/strict";
import { test } from "node:test";
import { once } from "node:events";
import { authorization, createListener } from "./neko7-mcp-http.mjs";

test("mandatory bearer authentication rejects empty keys and bad values", () => {
  for (const secret of ["", " ", "a\nb"]) assert.throws(() => authorization(secret));
  const accept = authorization("fixture\n");
  assert(accept({ authorization: "Bearer fixture" }));
  assert(accept({ "x-api-key": "fixture" }));
  assert(!accept({ authorization: "Bearer wrong" }));
  assert(!accept({}));
});

test("stateless SDK HTTP requests share one backend but isolate RPC responses", async t => {
  let calls = 0;
  const seen = [];
  const backend = {
    getServerVersion: () => ({ name: "fixture", version: "1" }),
    getInstructions: () => "fixture backend",
    async request(request) {
      seen.push(request.method);
      if (request.method === "tools/list") return { tools: [{ name: "echo", description: "fixture", inputSchema: { type: "object" } }] };
      assert.equal(request.method, "tools/call");
      assert.equal(request.params._meta?.progressToken, undefined);
      const n = ++calls;
      // Deliberately finish overlapping requests in a different order.
      await new Promise(r => setTimeout(r, n % 2 ? 15 : 1));
      return { content: [{ type: "text", text: request.params.arguments.value }] };
    },
  };
  const listener = createListener(backend, { secret: "fixture", origin: "http://127.0.0.1" });
  listener.listen(0, "127.0.0.1");
  await once(listener, "listening");
  t.after(() => new Promise(resolve => { listener.close(resolve); listener.closeAllConnections(); }));
  const url = "http://127.0.0.1:" + listener.address().port + "/mcp";
  const headers = { Authorization: "Bearer fixture", Accept: "application/json, text/event-stream", "Content-Type": "application/json" };
  const rpc = (method, params, extra = {}) => fetch(url, { method: "POST", headers: { ...headers, ...extra }, body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }) });
  assert.equal((await fetch(url)).status, 401);
  assert.equal((await fetch(url, { headers })).status, 405);
  assert.equal((await rpc("tools/list", {}, { "Mcp-Session-Id": "old" })).status, 404);
  assert.equal((await rpc("tools/list", {}, { Origin: "https://other.invalid" })).status, 403);
  for (let i = 0; i < 20; i++) {
    const init = await rpc("initialize", { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "fixture", version: "1" } });
    assert.equal(init.status, 200);
    assert.equal(init.headers.get("mcp-session-id"), null);
    const message = await init.json();
    assert.equal(message.result.instructions, "fixture backend");
  }
  assert.equal(seen.length, 0);
  const listed = await (await rpc("tools/list", {})).json();
  assert.equal(listed.result.tools[0].name, "echo");
  const values = Array.from({ length: 16 }, (_, i) => "call-" + i);
  const results = await Promise.all(values.map(async value => {
    const response = await rpc("tools/call", { name: "echo", arguments: { value }, _meta: { progressToken: 1 } });
    assert.equal(response.status, 200);
    const message = await response.json();
    assert.equal(message.id, 1);
    return message.result.content[0].text;
  }));
  assert.deepEqual(results, values);
  assert.equal(calls, values.length);
});
