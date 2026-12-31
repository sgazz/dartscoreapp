import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
const browser = await chromium.launch();
try {
  const p = await browser.newPage();
  p.setDefaultTimeout(5000);
  await p.goto("http://127.0.0.1:18732/darts/?controller");
  await p.locator("[name=name]").fill(randomUUID());
  await p.locator("[name=password]").fill(randomUUID());
  await p.locator("#register").click();
  await p.getByText("+ 501").click();
  const selected = p.getByLabel("Match", { exact: true });
  await selected.locator("option").first().waitFor({ state: "attached" });
  const id = await selected.inputValue();
  assert.match(id, /^[0-9a-f-]{36}$/);
  await p.getByText("20", { exact: true }).click();
  await p.getByText("Replay", { exact: false }).click();
  await p.getByText("View revision").click();
  p.once("dialog", (d) => d.accept());
  await p.getByText("Practice from here").click();
  await p.getByText("Replay · Pregled · Practice", { exact: false }).waitFor();
  await selected.locator("option").nth(1).waitFor({ state: "attached" });
  assert.notEqual(await selected.inputValue(), id);
  const original = await p.evaluate(
    async (id) => (await fetch("/api/v1/matches/" + id + "/live")).json(),
    id,
  );
  assert.equal(original.revision, 2);
  assert.equal(original.players[0].score, 481);
  console.log("Replay browser passed");
} finally {
  await browser.close();
}
