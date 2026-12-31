import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import { mkdir } from "node:fs/promises";
import assert from "node:assert/strict";
const url = "http://127.0.0.1:18731/darts/";
const browser = await chromium.launch();
try {
  await mkdir("test-results", { recursive: true });
  const tv = await browser.newPage(),
    ctrl = await browser.newPage();
  tv.setDefaultTimeout(4500);
  const frames = [];
  tv.on("websocket", (w) =>
    w.on("framereceived", (f) => frames.push(JSON.parse(f.payload))),
  );
  await tv.goto(url);
  const code = (await tv.locator("h1").innerText()).replaceAll(" ", "");
  await ctrl.goto(url + "?controller");
  await ctrl.locator("[name=name]").fill(randomUUID());
  await ctrl.locator("[name=password]").fill(randomUUID());
  await ctrl.locator("#register").click();
  await ctrl.locator("[aria-label=Players]").fill("Ana, Marko");
  await ctrl.getByText("+ 501").click();
  await ctrl.locator('[placeholder="TV code"]').fill(code);
  await ctrl.getByText("Connect to TV").click();
  await tv.waitForSelector(".digits");
  const visit = async (n) => {
    await ctrl.locator("[name=total]").fill(String(n));
    await ctrl.getByText("Visit", { exact: true }).click();
  };
  for (const n of [180, 120, 151, 140]) await visit(n);
  await tv.waitForSelector(".board");
  assert.deepEqual(await tv.locator(".digits").allTextContents(), [
    "170",
    "241",
  ]);
  for (const [width, height] of [
    [1280, 720],
    [1366, 768],
    [1920, 1080],
    [2560, 1440],
    [3840, 2160],
    [1024, 768],
  ]) {
    await tv.setViewportSize({ width, height });
    assert.equal(
      await tv.evaluate(() =>
        [
          ...document.querySelectorAll(
            ".tv,.players,article,.digits,.tiles,footer",
          ),
        ].every(
          (x) =>
            x.scrollHeight <= x.clientHeight + 1 &&
            x.scrollWidth <= x.clientWidth + 1,
        ),
      ),
      true,
    );
    await tv.screenshot({ path: "test-results/" + width + ".png" });
  }
  let times = [];
  for (let n of ["110", "50"]) {
    await ctrl.getByText("Triple", { exact: true }).click();
    const t = Date.now();
    await ctrl.getByText("20", { exact: true }).click();
    await tv.getByText(n, { exact: true }).first().waitFor();
    times.push(Date.now() - t);
  }
  await ctrl.getByText("Bull", { exact: true }).click();
  await tv.getByText("LEG WON", { exact: false }).first().waitFor();
  assert(frames.some((f) => f.state?.checkout?.join() === "T20,T20,Bull"));
  await ctrl.getByText("Disconnect", { exact: true }).click();
  await tv.waitForSelector(".pair h1");
  console.log(
    "paired, visits, 6 viewports, checkout, leg, revocation passed",
    times,
  );
} finally {
  await browser.close();
}
