import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
const url = "http://127.0.0.1:18731/";
const browser = await chromium.launch();
try {
  const controller = await browser.newContext({
    extraHTTPHeaders: { "X-Dart-Client": "1" },
  });
  async function send(path, data) {
    const r = await controller.request.post(url + "api/v1/" + path, { data });
    assert(r.ok(), await r.text());
    return await r.json();
  }
  await send("auth/register", { name: randomUUID(), password: randomUUID() });
  let s = await send("matches", { names: ["Ana", "Marko", "Ivan", "Maja"] });
  const displays = await Promise.all(
    [1, 2].map(async () => {
      const tv = await browser.newPage({
        viewport: { width: 1280, height: 720 },
      });
      tv.setDefaultTimeout(4000);
      await tv.goto(url + "darts/");
      const code = (await tv.locator("h1").innerText()).replaceAll(" ", "");
      await send("displays/pair/" + s.matchId, { code });
      await tv.waitForSelector(".digits");
      return tv;
    }),
  );
  const ms = [];
  for (let i = 0; i < 50; i++) {
    const t = performance.now();
    s = await send("matches/" + s.matchId + "/events", {
      op: randomUUID(),
      base: s.revision,
      action: { kind: "dart", value: 1 },
    });
    const expected = s.players.map((p) => p.score).join(",");
    await Promise.all(
      displays.map((tv) =>
        tv.waitForFunction(
          (e) =>
            Array.from(document.querySelectorAll(".digits"))
              .map((n) => n.textContent)
              .join(",") === e,
          expected,
        ),
      ),
    );
    ms.push(Math.round(performance.now() - t));
  }
  ms.sort((a, b) => a - b);
  console.log({ samples: ms.length, median: ms[24], p95: ms[47], max: ms[49] });
  await displays[0].context().setOffline(true);
  await displays[0].locator("aside").waitFor({ timeout: 16000 });
  await displays[0].context().setOffline(false);
  await displays[0]
    .locator("aside")
    .waitFor({ state: "hidden", timeout: 16000 });
  console.log("offline and reconnect OK");
} finally {
  await browser.close();
}
