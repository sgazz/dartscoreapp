import { chromium } from "playwright";
import { randomUUID } from "node:crypto";
import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
await mkdir("test-results", { recursive: true });
const browser = await chromium.launch();
const base = "http://127.0.0.1:18731/";
try {
  const client = await browser.newContext({
    extraHTTPHeaders: { "X-Dart-Client": "1" },
  });
  const tv = await browser.newPage({ viewport: { width: 1366, height: 768 } });
  tv.setDefaultTimeout(4500);
  const send = async (path, data, method = "POST") => {
    const r = await client.request.fetch(base + "api/v1/" + path, {
      method,
      data,
    });
    assert(r.ok(), await r.text());
    return r.json();
  };
  await send("auth/register", { name: randomUUID(), password: randomUUID() });
  await tv.goto(base + "darts/");
  const code = (await tv.locator("h1").innerText()).replaceAll(" ", "");
  const id = randomUUID();
  let seq = 0;
  const players = ["Ana", "Marko", "Ivan", "Maja"];
  for (const mode of [
    "Cricket",
    "Shanghai",
    "Killer",
    "Highscore",
    "Checkout",
    "Around",
    "Bob’s 27",
    "Cup",
  ]) {
    const practice = seq >= 4;
    const payload = {
      mode,
      names: practice ? ["Ana"] : players,
      scores: practice
        ? [mode === "Checkout" ? 170 : mode === "Around" ? 7 : 12]
        : mode === "Killer"
          ? [1, 2, 0, 3]
          : [30, 40, 60, 100],
      marks:
        mode === "Cricket"
          ? players.map(() => [1, 0, 2, 3, 3, 1, 2])
          : mode === "Killer"
            ? players.map((_, i) => [i + 1, i])
            : [[1, 3]],
      target: mode === "Checkout" ? 170 : 7,
      total: 10,
      darts: 2,
      value: 2,
      rounds: [
        [
          ["Ana", "Ivan", "Ana"],
          ["Marko", "Maja", "Marko"],
        ],
        [["Ana", "Marko", ""]],
      ],
    };
    await send("mirror/" + id + "/" + ++seq, payload, "PUT");
    if (seq === 1) await send("displays/pair/" + id, { code });
    await tv
      .locator(".other header")
      .getByText(mode, { exact: true })
      .waitFor();
    await tv.screenshot({ path: "test-results/mode" + seq + ".png" });
    assert(
      await tv.evaluate(
        () => document.documentElement.scrollHeight <= innerHeight,
      ),
    );
    console.log(mode, "ok");
  }
  await tv.reload();
  await tv.locator(".bracket").waitFor();
} finally {
  await browser.close();
}
