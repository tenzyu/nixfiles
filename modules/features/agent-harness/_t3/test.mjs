import assert from "node:assert/strict";
import { mkdir, symlink, unlink, writeFile } from "node:fs/promises";
import { commandReader, withHarnessCommands } from "./harnessCommands.ts";
import { harnessReplacement, harnessTriggerText, pendingSlashCursor, withHarnessItems } from "./harnessMenu.ts";

const read = commandReader(process.cwd());
assert.deepEqual(await read(), []);
for (const name of ["first", "second", "broken"]) {
  const root = name + "/share/agent-harness";
  await mkdir(root, { recursive: true });
  const tag = "[command:" + name + "]";
  await writeFile(root + "/composer.json", name === "broken" ? "{" : JSON.stringify([
    { scope: "builtin", command: name, description: "test", tag },
    { scope: "builtin", command: "invalid", description: "test", tag: "bad" },
  ]));
  await symlink(name, "selected");
  const commands = await read();
  if (name === "broken") {
    assert.deepEqual(commands, []);
    break;
  }
  assert.deepEqual(commands.map(c => c.name), [name]);
  const native = { slashCommands: [], skills: [{ name }] };
  assert.deepEqual(withHarnessCommands([native], commands), [native]);
  for (const [prefix, kind] of [["$", "skill"], ["/", "slash-command"]]) {
    const items = withHarnessItems([], commands, { kind, rangeStart: 0, query: name }, prefix + name);
    assert.equal(items[0].tag, tag);
  }
  await unlink("selected");
}

const commands = [
  { name: "play-de-spaghetti", input: { hint: "[playbook:de-spaghetti]" } },
  { name: "play-reflect", input: { hint: "[playbook:reflect]" } },
  { name: "review", input: { hint: "[command:review]" } },
];
const model = { type: "slash-command", id: "slash:model" };

// Use the same token offsets as the editor, including a caret before existing text.
function menu(text, cursor = text.length) {
  const token = /(?:^|\s)\/([^\s/\\]*)$/.exec(harnessTriggerText(text, cursor).slice(0, cursor));
  assert.ok(token, text);
  const query = token[1];
  const trigger = { kind: "slash-command", query, rangeStart: cursor - query.length - 1, rangeEnd: cursor };
  const items = withHarnessItems([model], commands, trigger, text);
  return { trigger, items };
}

function choose(text, cursor = text.length) {
  const { trigger, items } = menu(text, cursor);
  const replacement = harnessReplacement(items[0], items, trigger, trigger, text);
  assert.ok(replacement);
  const end = cursor + Number(text[cursor] === " ");
  return text.slice(0, trigger.rangeStart) + replacement + text.slice(end);
}

assert.equal(menu("/").items[0], model);
assert.equal(menu("/mo").items[0], model);
const before = "コマンド送れねぇ。 先頭でしかコマンド補完出ないんだけど。 ";
const after = " ←これちゃんと";
const draft = before + after;
const caret = before.length;
for (const token of ["/", "/play-reflect", "／play-reflect", "／ｐｌａｙ－ｒｅｆｌｅｃｔ"]) {
  const text = before + token + after;
  const end = caret + token.length;
  assert.equal(pendingSlashCursor({ text: draft, cursor: caret }, text, caret), end);
  assert.equal(pendingSlashCursor({ text: draft, cursor: caret }, text, end), undefined);
  assert.equal(pendingSlashCursor({ text, cursor: caret }, text, caret), undefined);
  const { trigger, items } = menu(text, end);
  assert.equal(trigger.rangeStart, caret);
  assert.equal(items[0].type, "harness");
  if (token !== "/") {
    assert.equal(choose(text, end), before + "[playbook:reflect]" + after);
  }
}
assert.equal(choose("🙂 /play-reflect続き", "🙂 /play-reflect".length), "🙂 [playbook:reflect] 続き");
const first = choose("/play-de-spaghetti");
assert.equal(first, "[playbook:de-spaghetti] ");
for (const gap of ["", " ", "\n", "　"]) {
  const prefix = first.trimEnd() + gap;
  for (const slash of ["/", "／"]) {
    assert.equal(menu(prefix + slash).items[0].type, "harness");
    const typed = prefix + slash + "re";
    const second = choose(typed + " suffix", typed.length);
    assert.equal(second, first.trimEnd() + (gap || " ") + "[command:review] suffix");
  }
}
assert.equal(choose(choose(first + "/re") + "/pla"), first + "[command:review] " + first);
const repeated = choose(first + "/play-reflect");
assert.equal(choose(repeated + "/re"), first + "[playbook:reflect] [command:review] ");
assert.equal(menu("日本語 /play-unknown").items[0], model);

const current = first + "/re";
const { trigger, items } = menu(current);
assert.equal(harnessReplacement(items[0], [], trigger, trigger, current), null);
assert.equal(harnessReplacement(items[0], items, trigger, menu(current + "v").trigger, current + "v"), null);
assert.equal(harnessReplacement(items[0], items, trigger, menu("x " + current).trigger, "x " + current), null);
assert.equal(harnessReplacement(items[0], items, trigger, trigger, first + "$re"), null);
for (const text of [
  "https://host/re", "a/re", "@file/re", "/tmp/re", "[other]/re", "abc[command:x]/re",
  "日本語／re", "https:／／host／re", "／tmp／re", "[other]／re", "abc[command:x]／re",
]) {
  assert.equal(harnessTriggerText(text, text.length), text);
}
