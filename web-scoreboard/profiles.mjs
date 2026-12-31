import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";

const browser = await chromium.launch();
const name = randomUUID(),
  password = randomUUID();
async function open(method) {
  const p = await browser.newPage();
  p.setDefaultTimeout(5000);
  await p.goto("http://127.0.0.1:18731/darts/?controller");
  await p.locator("[name=name]").fill(name);
  await p.locator("[name=password]").fill(password);
  await p.locator("#" + method).click();
  await p.getByText("Manage profiles", { exact: false }).click();
  return p;
}
async function save(page, text) {
  await page.getByLabel("Profile name").fill(text);
  await page.getByText("Save profile").click();
}
try {
  const a = await open("register");
  await a.getByText("New profile").click();
  await save(a, "First");
  await a.getByText("Edit · First").click();
  const b = await open("login");
  await b.getByText("Edit · First").click();
  await b.getByText("Statistics & sessions", { exact: false }).click();
  await b.getByText("Refresh overview").click();
  await b.getByText("Active sessions · 2").waitFor();
  await save(a, "First change");
  await a.getByText("Edit · First change").waitFor();
  await save(b, "Second change");
  await b.getByText("Review my edit on latest version").waitFor();
  assert.equal(
    await b.getByLabel("Profile name").inputValue(),
    "Second change",
  );
  await b.getByText("Review my edit on latest version").click();
  await b.getByText("Save profile").click();
  await b.getByText("Edit · Second change").click();
  b.once("dialog", (d) => d.accept());
  await b.getByText("Delete profile").click();
  await b.getByText("New profile").waitFor();
  const changes = await a.evaluate(async () =>
    (
      await fetch("/api/v1/sync?after=0", { headers: { "X-Dart-Client": "1" } })
    ).json(),
  );
  assert.deepEqual(
    changes.map((c) => c.revision),
    [1, 2, 3, 4],
  );
  assert.equal(changes[3].payload, null);
  console.log(
    "Two browser sessions: create, concurrent edit, conflict, rebase, delete passed",
  );
} finally {
  await browser.close();
}
