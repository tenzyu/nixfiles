import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

// Patch the pinned npm distribution, not a second server. Every anchor must
// match exactly once. An upstream layout change fails the package build.
const root = process.argv[2];
if (!root) throw new Error("Expected supergateway package directory");
const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
if (pkg.version !== "4.3.1") throw new Error("Re-evaluate session policy for " + pkg.version);

function patch(path, edits) {
  const file = join(root, "dist", path);
  let source = readFileSync(file, "utf8");
  for (const [anchor, replacement] of edits) {
    if (source.indexOf(anchor) < 0 || source.indexOf(anchor) !== source.lastIndexOf(anchor)) {
      throw new Error(path + ": upstream anchor changed: " + anchor);
    }
    source = source.replace(anchor, () => replacement);
  }
  writeFileSync(file, source);
}

const positiveEnv = (name) => {
  const value = process.env[name];
  if (value === undefined) return null;
  const number = Number(value);
  if (!/^[1-9][0-9]*$/.test(value) || !Number.isSafeInteger(number)) {
    throw new Error("Invalid " + name);
  }
  return number;
};
function readLimit(name) {
  return "const neko7Limit = (" + positiveEnv.toString() + ")(" + JSON.stringify(name) + ");\n";
}

patch("lib/ownedChildProcesses.js", [
  ["own(child) {", "get ownedCount() { return this.children.size; }\n    own(child) {"],
]);

patch("gateways/statefulSessions.js", [
  ["export class StatefulSessions {", readLimit("NEKO7_MCP_MAX_SESSIONS") +
    "export class StatefulSessions {\n    neko7Opening = 0;"],
  ["transport = await this.open(res);", 
    "if (neko7Limit !== null && this.children.ownedCount + this.neko7Opening >= neko7Limit) {\n" +
    "                this.logger.info('neko7 session admission rejected');\n" +
    "                res.setHeader('Retry-After', '5');\n" +
    "                res.status(503).json({ jsonrpc: '2.0', error: { code: -32000, message: 'MCP session capacity reached' }, id: req.body.id ?? null });\n" +
    "                return;\n" +
    "            }\n" +
    "            this.neko7Opening++;\n" +
    "            try { transport = await this.open(res); }\n" +
    "            finally { this.neko7Opening--; }\n" +
    "            if (res.destroyed || res.writableEnded) return;"],
]);

patch("gateways/statefulSession.js", [
  ["transport.onmessage = (msg) => this.fromClient(msg);",
    "const abandonUninitialized = () => {\n" +
    "            if (this.initializedSessionId || this.childStopped) return;\n" +
    "            transport.close().catch((error) => {\n" +
    "                logger.error('Failed to close abandoned initialize:', error);\n" +
    "                this.stopChild('abandoned initialize');\n" +
    "            });\n" +
    "        };\n" +
    "        res.once('finish', abandonUninitialized);\n" +
    "        res.once('close', abandonUninitialized);\n" +
    "        transport.onmessage = (msg) => this.fromClient(msg);"],
  ["transport.onerror = (err) => {",
    "if (res.destroyed || res.writableEnded) abandonUninitialized();\n        transport.onerror = (err) => {"],
]);

patch("lib/sessionLivenessProbe.js", [
  ["export class SessionLivenessProbe {", readLimit("NEKO7_MCP_SSE_LEASE_MS") +
    "export class SessionLivenessProbe {"],
  ["this.staleEligible = true;", 
    "this.staleEligible = true;\n" +
    "            if (neko7Limit !== null && this.active && !this.activeRequests) {\n" +
    "                this.logger.info('neko7 idle SSE lease expired');\n" +
    "                this.stop();\n" +
    "                this.stale();\n" +
    "            }"],
  ["}, this.staleAfterMs);", "}, neko7Limit ?? this.staleAfterMs);"],
  ["if (!this.answered) {", "if (!this.answered && neko7Limit === null) {"],
]);
