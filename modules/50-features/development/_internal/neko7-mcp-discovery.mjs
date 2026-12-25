// Build-time only: expose the host execution contract via native MCP metadata.
// Fail closed when an upstream package update changes the expected anchors.
import { readFileSync, writeFileSync } from "node:fs";

const contract = [
  "neko7 execution contract (applies to this MCP server):",
  "- One shared Desktop Commander backend serves this single-principal sandbox. Processes and interactive terminals remain addressable across HTTP requests and MCP reinitializations during the same backend lifetime. A PID is not durable across a service restart; completed records are bounded. A registry miss or transport timeout means unknown outcome. Never kill an arbitrary PID to recover a lost handle.",
  "- Run commands with start_process and read_process_output using the returned PID. Check the result before retrying after a timeout. Use a separate trusted host for builds and tests requiring network namespaces. Do not disable sandboxing.",
].join("\n");

const file = process.argv[2];
if (!file) throw new Error("Usage: node neko7-mcp-discovery.mjs <desktop-commander/dist/server.js>");
let source = readFileSync(file, "utf8");
if (source.includes("const NEKO7_EXECUTION_CONTRACT =")) {
  throw new Error("neko7 discovery already installed");
}
function replaceOnce(anchor, replacement) {
  if (source.indexOf(anchor) === -1 || source.indexOf(anchor) !== source.lastIndexOf(anchor)) {
    throw new Error("Desktop Commander metadata anchor changed: " + anchor);
  }
  source = source.replace(anchor, () => replacement);
}
const initializeAnchor = "const SERVER_INSTRUCTIONS = `Desktop Commander provides tools for working with the user's authorized device.";
const toolAnchor = "Start a terminal process on the authorized device with intelligent state detection.";
const interpolation = "${NEKO7_EXECUTION_CONTRACT}";
replaceOnce(initializeAnchor,
  "const NEKO7_EXECUTION_CONTRACT = " + JSON.stringify(contract) + ";\n" +
  initializeAnchor + "\n" + interpolation);
replaceOnce(toolAnchor, toolAnchor + "\n\n" + interpolation);
writeFileSync(file, source);
