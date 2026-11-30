// Build-time only: expose the host execution contract via native MCP metadata.
// Fail closed when an upstream package update changes the expected anchors.
import { readFileSync, writeFileSync } from "node:fs";

const contract = [
  "neko7 execution contract (applies to this MCP server):",
  "- Use start_process for short commands and ordinary workspace operations. Terminal sessions and their PIDs are ephemeral.",
  "- For Nix builds, including flake checks and compilation, use the durable hermetic worker instead of a direct long-running nix build.",
  "- In the target repository under /var/lib/neko7-mcp, run: neko7-build submit <installable> (for example, neko7-build submit .#checks.x86_64-linux.validation). It returns a persistent job ID, not a build result.",
  "- Use neko7-build list, neko7-build status <job-id>, neko7-build logs <job-id>, and neko7-build cancel <job-id>. Poll status with bounded short calls; recover the job ID with list after reconnecting. Do not treat an MCP timeout as a job failure or resubmit automatically.",
  "- States: queued, running, succeeded, failed, cancelled, interrupted. Only succeeded with exitCode=0 establishes build completion. Logs and successful result symlinks are in ~/.local/state/neko7-build/jobs/<job-id>/.",
  "- The worker uses a private Nix store with sandbox=true and sandbox-fallback=false. Direct nix eval and cached operations may work; if nix develop or nix shell needs a build, submit the required installable to the worker first. Never disable sandboxing as a workaround.",
  "- The worker runs one submitted job at a time; the source is not snapshotted at submission. Do not mutate its workspace while queued or running; use immutable flake references where appropriate.",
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
