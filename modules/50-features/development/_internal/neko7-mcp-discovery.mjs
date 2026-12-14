// Build-time only: expose the host execution contract via native MCP metadata.
// Fail closed when an upstream package update changes the expected anchors.
import { readFileSync, writeFileSync } from "node:fs";

const contract = [
  "neko7 execution contract (applies to this MCP server):",
  "- One shared Desktop Commander backend serves this single-principal sandbox. Short commands and interactive terminals remain addressable across HTTP requests and MCP reinitializations during the same backend lifetime. A PID is not durable across a service restart; completed records are bounded. A registry miss or transport timeout means unknown outcome. Never kill an arbitrary PID to recover a lost handle.",
  "- Use neko7-exec capabilities to discover the available runtimes (null means absent from the worker PATH). Use a repository-provided development environment rather than installing every runtime.",
  "- For noninteractive tests, scripts and long commands use neko7-exec submit -- <program> <args...>. Explicit shell syntax requires bash -c. It returns a persistent job ID. Use neko7-exec status <id>, logs <id> (stdout), logs <id> --stream stderr, list, and cancel <id> in independent short calls.",
  "- For local TCP/UDP integration tests use neko7-exec --profile loopback submit -- PROGRAM ARGS...; this runs in a dedicated private network namespace with only loopback. Prepare dependencies using the ordinary Nix build worker first. Use the same --profile for status, logs and cancel. Do not change host firewall or namespace restrictions.",
  "- TLC 1.7.4 needs a TCP bind for local RMI even in single-worker mode. Use the loopback profile for tlc, and tlasany for syntax checks in the regular build sandbox. Do not relax the TCP bind restrictions.",
  "- For benchmarks use neko7-exec --profile benchmark submit -- PROGRAM ARGS...; it waits for other durable workers to complete cleanup and pins the command to one allowed CPU. This excludes cooperating job workers, not interactive sessions or unrelated host load. The CPU is recorded in affinity.json. Keep benchmarks and builds separate.",
  "- For uncertain submission delivery choose a random 32-character lowercase hexadecimal ID before the call and use neko7-exec submit --id <id> -- <program> <args...>. For Nix builds use neko7-build submit --id <id> <installable>. Reuse that ID only for the identical request and working directory. Check status first after reconnecting; retry the same ID only if unknown or unpublished. Do not start a second job merely because a response was lost.",
  "- Noninteractive jobs run in a separate systemd unit with the same filesystem and network isolation as the listener. Only foreground execution is supported; no stdin or interactive session. One job runs per profile at a time; output and status remain on disk. Only succeeded with exitCode=0 establishes success. A null exitCode is not a successful exit. Nix builds still use neko7-build.",
  "- For Nix builds, including flake checks and compilation, use the durable hermetic worker instead of a direct long-running nix build.",
  "- In the target repository under /var/lib/neko7-mcp, run: neko7-build submit <installable> (for example, neko7-build submit .#checks.x86_64-linux.validation). It returns a persistent job ID, not a build result.",
  "- For a batch within the batch.maxJobs limit reported by neko7-exec capabilities, choose a batch ID and use neko7-build submit-batch --id ID INSTALLABLE...; query neko7-build batch-status ID. The batch manifest and deterministic child IDs allow an interrupted submission to be repaired by retrying the identical request. Individual jobs are independent, not a transaction. status ID... accepts multiple job IDs.",
  "- Use neko7-build list, neko7-build status <job-id>, neko7-build logs <job-id>, and neko7-build cancel <job-id>. Poll status with bounded short calls; recover by the preselected ID, or inspect list if no ID was preselected. Do not treat an MCP timeout as a job failure or resubmit automatically.",
  "- Build states: unpublished, queued, running, finishing, succeeded, failed, cancelled, interrupted. Only succeeded with exitCode=0 establishes build completion. Logs and successful result symlinks are in ~/.local/state/neko7-build/jobs/<job-id>/.",
  "- The worker uses a private Nix store with sandbox=true and sandbox-fallback=false. Direct nix eval and cached operations may work; if nix develop or nix shell needs a build, submit the required installable to the worker first. Never disable sandboxing as a workaround.",
  "- Each worker runs one submitted job at a time; the source is not snapshotted at submission. Do not mutate its workspace while queued or running; use immutable flake references where appropriate.",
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
