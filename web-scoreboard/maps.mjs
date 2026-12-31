import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
const browser = await chromium.launch();
const url = "http://127.0.0.1:18732/darts/";
try {
  const tv = await browser.newPage({ viewport: { width: 1280, height: 720 } });
  const ctrl = await browser.newPage();
  for (const p of [tv, ctrl]) p.setDefaultTimeout(6500);
  await tv.addInitScript(() => {
    window.cues = 0;
    window.locks = 0;
    Object.defineProperty(navigator, "wakeLock", {
      value: {
        request: async (type) => {
          if (type !== "screen") throw Error("Unexpected lock");
          window.locks++;
          const lock = new EventTarget();
          lock.release = async () => {
            lock.released = true;
            window.locks--;
            lock.dispatchEvent(new Event("release"));
          };
          return lock;
        },
      },
    });
    const original = AudioContext.prototype.createOscillator;
    AudioContext.prototype.createOscillator = function () {
      window.cues++;
      return original.call(this);
    };
    const Socket = window.WebSocket;
    window.WebSocket = class extends Socket {
      constructor(...args) {
        super(...args);
        window.liveSocket = this;
      }
    };
  });
  await tv.goto(url);
  const full = tv.getByLabel("Fullscreen");
  if (await tv.evaluate(() => document.fullscreenEnabled)) {
    await full.click();
    await tv.waitForFunction(() => !!document.fullscreenElement);
    await full.click();
    await tv.waitForFunction(() => !document.fullscreenElement);
  }
  const awake = tv.getByLabel("Keep awake");
  await awake.click();
  await tv.waitForFunction(() => window.locks === 1);
  await awake.click();
  await tv.waitForFunction(() => window.locks === 0);
  const code = (await tv.locator("h1").innerText()).replaceAll(" ", "");
  await ctrl.goto(url + "?controller");
  await ctrl.locator("[name=name]").fill(randomUUID());
  await ctrl.locator("[name=password]").fill(randomUUID());
  await ctrl.locator("#register").click();
  await ctrl.getByLabel("Players", { exact: true }).fill("Ana");
  await ctrl.locator('label:has-text("Legs") select').selectOption("1");
  await ctrl.getByText("+ 501").click();
  await ctrl.locator('[placeholder="TV code"]').fill(code);
  await ctrl.getByText("Connect to TV").click();
  await ctrl.getByText("TV settings", { exact: true }).click();
  for (const k of ["clock", "heatmap", "sound"])
    await ctrl.locator("[name=" + k + "]").check();
  await ctrl.locator("[name=animation]").uncheck();
  await ctrl.getByText("Apply", { exact: true }).click();
  await tv.locator(".tvclock").waitFor();
  assert.equal(await tv.locator(".score-pop").count(), 0);
  await tv.getByText("Enable sound").click();
  await tv.locator(".tv-sound[aria-pressed=true]").waitFor();
  async function triple() {
    await ctrl.getByText("Triple", { exact: true }).click();
    await ctrl.getByText("20", { exact: true }).click();
  }
  for (let i = 0; i < 3; i++) await triple();
  await tv.locator(".live-heat").waitFor();
  await tv.waitForFunction(() => window.cues === 1);
  assert.equal(
    await tv.locator(".live-heat [data-field=T20] title").textContent(),
    "T20 · 3",
  );
  await tv.locator(".screen-tools:not(.shown)").waitFor({ state: "attached" });
  await tv.screenshot({ path: "test-results/heat.png" });
  await tv.evaluate(() => window.liveSocket.close());
  await tv.waitForFunction(() => window.liveSocket.readyState === 1);
  await tv.waitForTimeout(250);
  assert.equal(await tv.evaluate(() => window.cues), 1);
  await ctrl.locator("[name=total]").fill("151");
  await ctrl.getByText("Visit", { exact: true }).click();
  await tv.locator('.board[aria-label="T20 → T20 → Bull"]').waitFor();
  assert.equal(await tv.locator(".live-heat").count(), 0);
  await triple();
  await triple();
  await ctrl.getByText("Bull", { exact: true }).click();
  await tv.waitForFunction(() => window.cues === 2);
  await ctrl.getByText("All modes", { exact: false }).click();
  await ctrl.getByText("Load statistics").click();
  await ctrl.locator(".heat-report").waitFor();
  await ctrl
    .locator(".heat-report")
    .screenshot({ path: "test-results/report.png" });
  await ctrl.getByLabel("Ring", { exact: true }).selectOption("3");
  assert.match(await ctrl.locator(".heat-report ol").innerText(), /T20\s+5/);
  await ctrl.getByLabel("Ring", { exact: true }).selectOption("2");
  assert.match(await ctrl.locator(".heat-report ol").innerText(), /Bull\s+1/);
  console.log(
    "TV heat, clock, cue count, reconnect, checkout priority, report filters passed",
  );
} finally {
  await browser.close();
}
