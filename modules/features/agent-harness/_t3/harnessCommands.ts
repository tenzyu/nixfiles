import { readFile, realpath } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ServerProvider } from "@t3tools/contracts";

type Commands = ServerProvider["slashCommands"];

// Nix generations are immutable. Resolve the selector before reading so a
// concurrent switch cannot associate one generation's data with another.
export function commandReader(state = join(homedir(), ".local/state/agent-harness")) {
  let cached: { path: string; commands: Commands } | undefined;
  return async (): Promise<Commands> => {
    try {
      const path = await realpath(join(state, "selected/share/agent-harness/composer.json"));
      if (cached?.path === path) return cached.commands;
      const rows: unknown = JSON.parse(await readFile(path, "utf8"));
      if (!Array.isArray(rows)) return [];
      const commands = rows.flatMap((row) =>
        row?.scope === "builtin" &&
        typeof row.tag === "string" &&
        /^\[(?:child:(?:guide|phase|pattern|deck|p)|playbook|command):[+a-zA-Z0-9_-]+\]$/.test(row.tag) &&
        typeof row.command === "string" && /^[a-z][a-zA-Z0-9_-]*$/.test(row.command) &&
        typeof row.description === "string" && row.description.trim()
          ? [{ name: row.command, description: row.description.trim(), input: { hint: row.tag } }]
          : [],
      );
      cached = { path, commands };
      return commands;
    } catch {
      return [];
    }
  };
}

export const readHarnessCommands = commandReader();

// Only decorate client RPC results. The registry is also used by agents.
export function withHarnessCommands(providers: readonly ServerProvider[], commands: Commands) {
  if (!commands.length) return [...providers];
  function append(catalog: Pick<ServerProvider, "slashCommands" | "skills">) {
    const existing = new Set([...catalog.slashCommands, ...catalog.skills].map((item) => item.name));
    return [...catalog.slashCommands, ...commands.filter(({ name }) => !existing.has(name))];
  }
  return providers.map((provider) => ({
    ...provider,
    slashCommands: append(provider),
    ...(provider.workspaceSnapshots && {
      workspaceSnapshots: provider.workspaceSnapshots.map((snapshot) => ({
        ...snapshot,
        slashCommands: append(snapshot),
      })),
    }),
  }));
}
