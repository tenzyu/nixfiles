// One authorized principal, one backend per systemd service incarnation.
// HTTP request lifetime and the OS process registry are deliberately unrelated.
import { createHash, timingSafeEqual } from "node:crypto";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import { pathToFileURL } from "node:url";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import {
  ListToolsRequestSchema, ListToolsResultSchema,
  CallToolRequestSchema, CallToolResultSchema,
  ListResourcesRequestSchema, ListResourcesResultSchema,
  ReadResourceRequestSchema, ReadResourceResultSchema,
  ListResourceTemplatesRequestSchema, ListResourceTemplatesResultSchema,
  ListPromptsRequestSchema, ListPromptsResultSchema,
  GetPromptRequestSchema, GetPromptResultSchema,
} from "@modelcontextprotocol/sdk/types.js";

const digest = value => createHash("sha256").update(value).digest();
export function authorization(secret) {
  // Production enrollment writes a single key. Empty or multiline credentials
  // must fail startup, never make the endpoint public.
  if (typeof secret !== "string" || !secret.trim() || /[\r\n]/.test(secret.trim()))
    throw new Error("Invalid MCP bearer credential");
  const expected = digest(secret.trim());
  return headers => {
    const bearer = /^Bearer[ \t]+(.+)$/i.exec(headers.authorization ?? "")?.[1];
    const candidates = [bearer, headers["x-api-key"]];
    let match = 0;
    for (const value of candidates)
      if (typeof value === "string") match |= Number(timingSafeEqual(expected, digest(value)));
    return match === 1;
  };
}
function error(res, status, message, headers = {}) {
  if (res.destroyed || res.writableEnded) return;
  if (res.headersSent) { res.destroy(); return; }
  res.writeHead(status, { "Content-Type": "application/json", ...headers });
  res.end(JSON.stringify({ jsonrpc: "2.0", id: null, error: { code: -32000, message } }));
}
// A capability is admitted only if the backend negotiated it and this
// transport implements its request family. Subscription, notification and
// callback subcapabilities are deliberately not forwarded.
const families = {
  tools: [
    [ListToolsRequestSchema, ListToolsResultSchema],
    [CallToolRequestSchema, CallToolResultSchema],
  ],
  resources: [
    [ListResourcesRequestSchema, ListResourcesResultSchema],
    [ReadResourceRequestSchema, ReadResourceResultSchema],
    [ListResourceTemplatesRequestSchema, ListResourceTemplatesResultSchema],
  ],
  prompts: [
    [ListPromptsRequestSchema, ListPromptsResultSchema],
    [GetPromptRequestSchema, GetPromptResultSchema],
  ],
};
function makeProtocol(backend, signal) {
  const info = backend.getServerVersion();
  if (!info) throw new Error("Backend handshake incomplete");
  const negotiated = backend.getServerCapabilities() ?? {};
  const enabled = Object.keys(families).filter(name => Object.hasOwn(negotiated, name));
  const server = new Server(info, {
    capabilities: Object.fromEntries(enabled.map(name => [name, {}])),
    instructions: backend.getInstructions(),
  });
  for (const [requestSchema, resultSchema] of enabled.flatMap(name => families[name]))
    server.setRequestHandler(requestSchema, async (request, extra) => {
      const params = request.params;
      // A client-local progress token is not a backend-global identity.
      const meta = params?._meta;
      const forwarded = meta && Object.hasOwn(meta, "progressToken")
        ? { ...request, params: { ...params, _meta: Object.fromEntries(Object.entries(meta).filter(([key]) => key !== "progressToken")) } }
        : request;
      const cancellation = extra?.signal ? AbortSignal.any([signal, extra.signal]) : signal;
      // This is a request deadline, NOT a session/worker lifetime. Uncertain
      // calls are not retried; long jobs use the durable job IDs.
      return backend.request(forwarded, resultSchema, { signal: cancellation, timeout: 300_000 });
    });
  return server;
}

export function createListener(backend, { secret, origin }) {
  const accepts = authorization(secret);
  return createServer(async (req, res) => {
    if (req.url !== "/mcp") return error(res, 404, "Not found");
    if (!accepts(req.headers)) return error(res, 401, "Valid MCP bearer required", { "WWW-Authenticate": 'Bearer realm="neko7-mcp"' });
    if (req.headers.origin !== undefined && req.headers.origin !== origin)
      return error(res, 403, "Origin not allowed");
    // Old clients must discard a stateful session ID from a previous
    // deployment. New initialize responses never allocate a session ID.
    if (req.headers["mcp-session-id"] !== undefined)
      return error(res, 404, "Session not found; initialize without a session ID");
    if (req.method !== "POST") return error(res, 405, "POST only", { Allow: "POST" });
    const cancellation = new AbortController();
    let protocol;
    res.once("close", () => {
      cancellation.abort();
      void protocol?.close().catch(() => {});
    });
    try {
      protocol = makeProtocol(backend, cancellation.signal);
      const transport = new StreamableHTTPServerTransport({
        sessionIdGenerator: undefined, enableJsonResponse: true,
      });
      await protocol.connect(transport);
      if (cancellation.signal.aborted) { await protocol.close(); return; }
      // The pinned SDK parses and bounds the body, negotiates content type,
      // validates JSON-RPC and owns the HTTP response lifecycle.
      await transport.handleRequest(req, res);
    } catch {
      // Never log the raw request, backend arguments or credential.
      error(res, 500, "MCP request failed");
      await protocol?.close().catch(() => {});
    }
  });
}

async function main() {
  const [host, portText, credential, command] = process.argv.slice(2);
  const port = Number(portText);
  if (!host || !Number.isInteger(port) || port < 1 || port > 65535 || !credential || !command)
    throw new Error("Expected host, port, credential file and backend executable");
  const secret = readFileSync(credential, "utf8");
  authorization(secret);
  const backend = new Client({ name: "neko7-mcp", version: "1" }, { capabilities: {} });
  // A single stdio connection, not one per initialization/request.
  const transport = new StdioClientTransport({
    command, args: ["--no-onboarding"], env: { ...process.env }, stderr: "inherit",
  });
  let stopping = false, listener;
  backend.onerror = () => console.error("neko7 MCP backend protocol error");
  backend.onclose = () => {
    if (!stopping) {
      console.error("neko7 MCP backend disconnected; restarting service");
      // systemd owns the entire cgroup, including detached descendants.
      process.exit(1);
    }
  };
  await backend.connect(transport, { timeout: 60_000 });
  listener = createListener(backend, { secret, origin: "http://" + host + ":" + port });
  listener.on("error", () => { console.error("neko7 MCP listener failed"); process.exit(1); });
  for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => {
    stopping = true;
    listener.close();
    listener.closeAllConnections();
    void backend.close().finally(() => process.exit(0));
  });
  listener.listen(port, host, () => console.info("neko7 MCP ready; one shared backend"));
}
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url)
  main().catch(() => { console.error("neko7 MCP startup failed"); process.exit(1); });
