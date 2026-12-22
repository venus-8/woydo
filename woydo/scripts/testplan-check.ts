#!/usr/bin/env bun
import { parseArgs } from "node:util";
import { resolve } from "node:path";

const { values } = parseArgs({
  options: { help: { type: "boolean", short: "h" }, root: { type: "string" } },
  strict: true,
});
if (values.help) {
  console.log("Usage: testplan-check.ts [--root <app-code-directory>]");
  process.exit(0);
}
const root = resolve(values.root ?? resolve(import.meta.dir, ".."));
const planNames = ["Core", "SimulatorOnly", "DeviceOnly"] as const;
const classes = new Set<string>();
for await (const path of new Bun.Glob("UITests/*.swift").scan({ cwd: root })) {
  const source = await Bun.file(resolve(root, path)).text();
  for (const match of source.matchAll(/^\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase\b/gm)) {
    classes.add(match[1]!);
  }
}

const plans = new Map<string, Set<string>>();
const errors: string[] = [];
for (const name of planNames) {
  let data: { testTargets?: Array<{ target?: { name?: string }; selectedTests?: string[] }> };
  try {
    data = await Bun.file(resolve(root, `TestPlans/${name}.xctestplan`)).json();
  } catch (error) {
    errors.push(`${name}: cannot read test plan (${error})`);
    plans.set(name, new Set());
    continue;
  }
  const targets = data.testTargets ?? [];
  const ui = targets.find((target) => target.target?.name === "woydoUITests");
  const unit = targets.some((target) => target.target?.name === "woydoTests");
  if (!ui || !Array.isArray(ui.selectedTests)) {
    errors.push(`${name}: woydoUITests must be present with an explicit selectedTests list`);
    plans.set(name, new Set());
  } else {
    plans.set(name, new Set(ui.selectedTests.map((entry) => entry.split("/")[0]!)));
  }
  if (unit !== (name === "Core")) errors.push(`${name}: woydoTests must be in Core only`);
}

for (const name of [...classes].sort()) {
  const owners = [...plans].filter(([, selected]) => selected.has(name)).map(([plan]) => plan);
  if (owners.length !== 1) {
    errors.push(`${name}: selected in ${owners.length} plans (${owners.join(", ") || "none"}), expected exactly 1`);
  }
}
for (const [name, selected] of plans) {
  for (const testClass of [...selected].sort()) {
    if (!classes.has(testClass)) errors.push(`${name}: selects '${testClass}', which is not a UI test class`);
  }
}
if (errors.length) {
  console.error("testplan-check FAILED:", ...errors.map((error) => `\n  - ${error}`));
  process.exit(1);
}
console.log(`testplan-check OK: ${classes.size} UI test classes selected exactly once; `
  + [...plans].map(([name, selected]) => `${name}=${selected.size}`).join(", "));
