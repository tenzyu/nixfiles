import assert from "node:assert/strict";
import { test } from "node:test";
import { pathToFileURL } from "node:url";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

process.env.NEKO7_MCP_MAX_SESSIONS = "2";
process.env.NEKO7_MCP_SSE_LEASE_MS = "80";
const root = process.argv[2];
const load = (path) => import(pathToFileURL(join(root, "dist", path)).href);
const { StatefulSessions } = await load("gateways/statefulSessions.js");
const { SessionLivenessProbe } = await load("lib/sessionLivenessProbe.js");
const { OwnedChildProcesses } = await load("lib/ownedChildProcesses.js");
const logger = { info() {}, error() {} };

test("reserve before asynchronous open; reject only new sessions; release on failure", async () => {
  const children = new OwnedChildProcesses(logger);
  assert.equal(children.ownedCount, 0);
  const stop = children.track(async () => {});
  assert.equal(children.ownedCount, 1);
  await stop();
  assert.equal(children.ownedCount, 0);
  const sessions = new StatefulSessions({}, children, logger, null);
  let opened = 0;
  let release;
  const barrier = new Promise(resolve => { release = resolve; });
  sessions.open = async () => {
    opened++;
    await barrier;
    throw new Error("fixture open failure");
  };
  const req = { headers: {}, body: { jsonrpc: "2.0", id: 1, method: "initialize",
    params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "test", version: "1" } } } };
  function response() {
    return { code: 200, setHeader() {}, status(code) { this.code = code; return this; }, json() {} };
  }
  const first = sessions.post(req, response());
  const second = sessions.post(req, response());
  const rejected = response();
  await sessions.post(req, rejected);
  assert.equal(opened, 2);
  assert.equal(rejected.code, 503);
  release();
  const results = await Promise.allSettled([first, second]);
  assert(results.every(result => result.status === "rejected"));
  assert.equal(sessions.neko7Opening, 0);
  const stopA = children.track(async () => {});
  const stopB = children.track(async () => {});
  const saturated = response();
  await sessions.post(req, saturated);
  assert.equal(saturated.code, 503);
  let reused = 0;
  sessions.transports.set("existing", { handleRequest: async () => { reused++; } });
  sessions.countResponse = () => {};
  sessions.watch = () => {};
  await sessions.post({ ...req, headers: { "mcp-session-id": "existing" } }, response());
  assert.equal(reused, 1);
  await Promise.all([stopA(), stopB()]);
  await assert.rejects(sessions.post(req, response()), /fixture open failure/);
  assert.equal(opened, 3);
});

test("never-answered and blocked-send SSE leases expire", async () => {
  for (const send of [async () => {}, () => new Promise(() => {})]) {
    let stale = 0;
    const probe = new SessionLivenessProbe(10, 10, 40, send, () => stale++, logger);
    try {
      probe.start();
      await delay(180);
      assert.equal(stale, 1);
    } finally { probe.close(); }
  }
});

test("active POST is protected; lease restarts at completion", async () => {
  let stale = 0;
  const probe = new SessionLivenessProbe(10, 10, 40, async () => {}, () => stale++, logger);
  try {
    probe.start();
    probe.requestStarted();
    await delay(180);
    assert.equal(stale, 0);
    probe.requestFinished();
    await delay(180);
    assert.equal(stale, 1);
  } finally { probe.close(); }
});

test("ping answers renew the idle lease", async () => {
  let stale = 0;
  const probe = new SessionLivenessProbe(10, 10, 40,
    async id => probe.accept({ jsonrpc: "2.0", id, result: {} }), () => stale++, logger);
  try {
    probe.start();
    await delay(240);
    assert.equal(stale, 0);
  } finally { probe.close(); }
});
