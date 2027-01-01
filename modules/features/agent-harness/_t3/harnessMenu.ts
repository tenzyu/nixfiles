import type { ComposerTrigger } from "../../composer-logic";
import type { ComposerCommandItem } from "./ComposerCommandMenu";
import type { ServerProvider } from "@t3tools/contracts";

export function withHarnessItems(
  items: ComposerCommandItem[],
  commands: ServerProvider["slashCommands"],
  trigger: ComposerTrigger | null,
  prompt: string,
): ComposerCommandItem[] {
  if (!trigger) return items;
  const prefix = prompt[trigger.rangeStart];
  if (
    !(trigger.kind === "skill" && prefix === "$") &&
    !(trigger.kind === "slash-command" && prefix === "/")
  ) return items;

  const query = trigger.query.trim().toLowerCase();
  const local = commands.flatMap(({ name, description, input }) => {
    const tag = input?.hint;
    if (!tag || !/^\[(?:child:(?:guide|phase|pattern|deck|p)|playbook|command):[+a-zA-Z0-9_-]+\]$/.test(tag)) return [];
    if (!name.toLowerCase().startsWith(query)) return [];
    return [{
      id: "harness:" + name,
      type: "harness" as const,
      label: prefix + name,
      description: description ?? name,
      tag,
    }];
  });
  if (!local.length) return items;
  const tags = new Set(local.map((item) => item.tag));
  const native = items.filter((item) =>
    item.type !== "provider-slash-command" || !tags.has(item.command.input?.hint ?? ""),
  );
  return query ? [...local, ...native] : [...native, ...local];
}
