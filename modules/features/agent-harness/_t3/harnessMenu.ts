import type { ComposerTrigger } from "../../composer-logic";
import type { ComposerCommandItem } from "./ComposerCommandMenu";
import type { ServerProvider } from "@t3tools/contracts";

const harnessTag = /^\[(?:child:(?:guide|phase|pattern|deck|p)|playbook|command):[+a-zA-Z0-9_-]+\]$/;

function followsHarnessTag(text: string, start: number) {
  const before = text.slice(0, start).trimEnd();
  const open = before.lastIndexOf("[");
  return open >= 0 &&
    (open === 0 || /\s/.test(before.charAt(open - 1))) &&
    harnessTag.test(before.slice(open));
}

// Normalize only the command token. Full-width ASCII maps one-to-one in UTF-16.
export function harnessTriggerText(text: string, cursor: number) {
  const slash = text.slice(0, cursor).search(/[/／][a-zA-Z0-9_Ａ-Ｚａ-ｚ０-９＿－-]*$/);
  if (slash < 0 || /^[^\s]*[/／\\]/.test(text.slice(cursor))) return text;
  const adjacent = text[slash - 1] === "]" && followsHarnessTag(text, slash);
  if (slash > 0 && !adjacent && !/\s/.test(text.charAt(slash - 1))) return text;
  const token = text.slice(slash, cursor);
  if (!adjacent && /^[\x00-\x7f]+$/.test(token)) return text;
  const before = adjacent ? text.slice(0, slash - 1) + " " : text.slice(0, slash);
  return before + token.normalize("NFKC") + text.slice(cursor);
}

// An IME may commit the text before publishing the new caret. Only the next
// selection at the end of this insertion may open the otherwise missed menu.
export function pendingSlashCursor(
  previous: { text: string; cursor: number } | null,
  text: string,
  cursor: number,
) {
  if (!previous || cursor !== previous.cursor || text.length <= previous.text.length) return;
  const end = cursor + text.length - previous.text.length;
  if (
    /^[/／]/.test(text.slice(cursor, end)) &&
    text.slice(0, cursor) === previous.text.slice(0, cursor) &&
    text.slice(end) === previous.text.slice(cursor)
  ) return end;
}

export function harnessReplacement(
  item: Extract<ComposerCommandItem, { type: "harness" }>,
  items: ComposerCommandItem[],
  shown: ComposerTrigger | null,
  trigger: ComposerTrigger,
  text: string,
) {
  if (
    !items.includes(item) ||
    shown?.kind !== trigger.kind ||
    shown.rangeStart !== trigger.rangeStart ||
    shown.rangeEnd !== trigger.rangeEnd ||
    shown.query !== trigger.query ||
    text[trigger.rangeStart] !== item.label.charAt(0) ||
    text.slice(trigger.rangeStart + 1, trigger.rangeEnd).normalize("NFKC") !== trigger.query
  ) return null;
  return (text[trigger.rangeStart - 1] === "]" ? " " : "") + item.tag + " ";
}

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
    !(trigger.kind === "slash-command" && (prefix === "/" || prefix === "／"))
  ) return items;

  const query = trigger.query.trim().toLowerCase();
  const local = commands.flatMap(({ name, description, input }) => {
    const tag = input?.hint;
    if (!tag || !harnessTag.test(tag)) return [];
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
  const inline = trigger.kind === "slash-command" && prompt.slice(0, trigger.rangeStart).trim() !== "";
  return query || inline
    ? [...local, ...native]
    : [...native, ...local];
}
