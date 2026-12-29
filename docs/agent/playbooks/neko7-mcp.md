# Use and test neko7 MCP

## Choose commands

Use MCP for read-only evaluation. Run builds, tests requiring independent
networking and CPU-intensive measurements on a separately authorized host.
Never connect MCP to the host Nix daemon or disable the sandbox.

Start with Desktop Commander `start_process`. For long commands, choose a short
wait and pass the returned PID to `read_process_output`. After disconnects,
check output and exit status. A timeout can hide success. Never automatically
retry unknown outcomes. Restarts invalidate handles and guarantee neither
result recovery nor duplicate prevention.

## Verification

    just check neko7-mcp-measurement
    just check neko7-mcp-vm

The KVM test checks reconnects, stable backend PID, cgroup restart after
backend crash, old store retention and reseeding on mount recreation.
Verify [private origin and Portal](../../human/cookbook/neko7-mcp.md#検証)
separately.
