import { chromium } from "playwright";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
const browser = await chromium.launch();
try {
  const p = await browser.newPage({ viewport: { width: 390, height: 844 } });
  p.setDefaultTimeout(5000);
  await p.goto("http://127.0.0.1:18732/darts/?controller");
  await p.locator("[name=name]").fill(randomUUID());
  await p.locator("[name=password]").fill(randomUUID());
  await p.locator("#register").click();
  await p.getByText("All modes", { exact: false }).click();
  assert.equal(
    await p.evaluate(async () => {
      const changes = ["Cricket", "Killer"].map((mode) => ({
        id: crypto.randomUUID(),
        kind: "modeResults",
        op: crypto.randomUUID(),
        base: 0,
        payload: {
          mode,
          date: Date.now() / 1000 - 978307200,
          players: [
            {
              name: "Demo",
              won: true,
              darts: 9,
              marks: 12,
              eliminations: 2,
              fields: { 20: { attempts: 3, hits: 2 } },
            },
          ],
        },
      }));
      return (
        await fetch("/api/v1/sync", {
          method: "POST",
          headers: { "Content-Type": "application/json", "X-Dart-Client": "1" },
          body: JSON.stringify(changes),
        })
      ).status;
    }),
    200,
  );
  await p.getByLabel("Statistics period").selectOption("30");
  await p.getByText("Load statistics").click();
  await p.getByText("MPR", { exact: true }).waitFor();
  assert.equal(
    await p
      .locator(".reports dt")
      .filter({ hasText: "MPR" })
      .locator("..")
      .locator("dd")
      .innerText(),
    "4",
  );
  await p.getByLabel("Mode and player").selectOption({ index: 1 });
  await p.getByText("Eliminations", { exact: true }).waitFor();
  assert.equal(await p.locator(".reports svg").count(), 1);
  assert.equal(await p.locator(".reports progress").count(), 1);
  assert.equal(
    await p.locator(".target-grid .mid strong").textContent(),
    "66%",
  );
  console.log("Mobile web statistics and trend passed");
} finally {
  await browser.close();
}
