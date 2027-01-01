import assert from "node:assert/strict";
import { mkdir, symlink, unlink, writeFile } from "node:fs/promises";
import { commandReader, withHarnessCommands } from "./harnessCommands.ts";
import { withHarnessItems } from "./harnessMenu.ts";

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
