import { Modes, type ModeFrame } from "./mode";
import { useEffect, useState } from "react";
import { createRoot } from "react-dom/client";
import { QRCodeSVG } from "qrcode.react";
import { Clock, Signals, ScreenTools } from "./features";
import { Board, colors, HeatReport, labelFor, type Heat } from "./board";
import "./style.css";
type Player = {
  heat?: Heat;
  name: string;
  score: number;
  legs: number;
  sets: number;
  average?: number;
  highest?: number;
  tons?: number;
  big?: number;
  maxima?: number;
  f9?: number;
  co?: number;
};
type Game = {
  source?: string;
  matchId: string;
  revision: number;
  game: number;
  mode?: ModeFrame;
  active: number;
  players: Player[];
  doubleOut: boolean;
  legs: number;
  sets: number;
  total: number;
  darts: string[];
  checkout: string[];
  status: string;
  event: string;
  winner?: number;
  previous?: { total: number };
};
type Settings = {
  sound?: boolean;
  animation?: boolean;
  clock?: boolean;
  heatmap?: boolean;
  mode?: string;
  language?: string;
  safe?: number;
  scale?: number;
  board?: boolean;
  route?: boolean;
};
type Screen = {
  state?: Game;
  settings?: Settings;
  code?: string;
  revoked?: boolean;
};
const api = "/api/v1/";
async function request(
  path: string,
  body?: unknown,
  method = body === undefined ? "GET" : "POST",
  retry = true,
): Promise<any> {
  const r = await fetch(api + path, {
    method,
    headers: { "Content-Type": "application/json", "X-Dart-Client": "1" },
    body: JSON.stringify(body),
    cache: "no-store",
  });
  if (
    r.status === 401 &&
    retry &&
    path !== "sessions/refresh" &&
    !path.startsWith("auth/")
  ) {
    await request("sessions/refresh", {}, "POST", false);
    return request(path, body, method, false);
  }
  if (!r.ok) throw Error(path + " · " + r.status);
  return r.json();
}
function Logo() {
  return (
    <strong className="logo">
      <i>◎</i> DARTSCORE <b>ULTIMA</b>
    </strong>
  );
}
function Score({
  s,
  pref = {},
  online,
}: {
  s: Game;
  pref?: Settings;
  online: boolean;
}) {
  if (s.mode)
    return (
      <Modes
        b={s.mode}
        statistics={pref.mode === "statistics"}
        route={s.checkout}
        clock={pref.clock}
        sr={pref.language === "sr"}
        online={online}
      />
    );
  const sr = pref.language === "sr",
    t = (a: string, b: string) => (sr ? b : a);
  const mode = pref.mode || "checkout",
    minimal = mode === "minimal",
    over = s.status === "completed";
  const detail = mode === "statistics" || over;
  const route = s.checkout || [];
  const board = route.length > 0 && mode === "checkout" && pref.board !== false;
  const locale = sr ? "sr-Latn-RS" : "en-US";
  const average = new Intl.NumberFormat(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 });
  const percent = new Intl.NumberFormat(locale, { style: "percent", maximumFractionDigits: 0 });
  const heat = s.players[s.active]?.heat;
  const showHeat =
    !board &&
    pref.heatmap &&
    heat &&
    Object.keys(heat).length > 0 &&
    s.status === "active" &&
    !minimal;
  const peakHit =
    heat &&
    Object.entries(heat)
      .filter(([key]) => +key > 3)
      .sort((a, b) => b[1] - a[1])[0];
  const count = s.players.length;
  const winner = s.winner == null ? "" : s.players[s.winner].name;
  const note =
    s.status === "leg"
      ? t("LEG WON", "OSVOJEN LEG")
      : s.status === "set"
        ? t("SET WON", "OSVOJEN SET")
        : over
          ? t("WINNER", "POBEDNIK") + " · " + winner
          : s.status === "paused"
            ? t("PAUSED", "PAUZA")
            : s.status === "abandoned"
              ? t("ABANDONED", "PREKINUTO")
              : s.event === "bust.detected"
                ? "BUST"
                : s.event === "leg.completed"
                  ? t("LEG WON", "OSVOJEN LEG")
                  : s.event === "set.completed"
                    ? t("SET WON", "OSVOJEN SET")
                    : s.previous?.total === 180
                      ? "180!"
                      : null;
  return (
    <main
      className={
        "tv " +
        (minimal ? "minimal " : "") +
        (detail ? "details " : "") +
        (board || showHeat ? "hasboard" : "")
      }
      style={
        {
          padding: (pref.safe ?? 3) + "vmin",
          "--scale": pref.scale ?? 1,
        } as React.CSSProperties
      }
    >
      <header>
        <Logo />
        {pref.clock && <Clock />}
        <strong>
          {s.game} · {s.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT"}
        </strong>
        <b className={online ? "green" : "red"}>
          ● {online ? t("LIVE", "UŽIVO") : t("OFFLINE", "BEZ VEZE")}
        </b>
      </header>
      <section className={"players n" + count}>
        {s.players.map((p, i) => (
          <article key={i} className={i === s.active ? "up" : ""}>
            <div className="top">
              <strong>
                {i === s.active ? "▸ " : ""}
                {p.name}
              </strong>
              {i === s.active && !over && s.status === "active" && (
                <small>{t("THROWING", "NA POTEZU")}</small>
              )}
            </div>
            <div
              key={p.score}
              className={
                pref.animation === false ? "digits" : "digits score-pop"
              }
            >
              {p.score}
            </div>
            <div className="metrics">
              <b>
                SET {p.sets}/{s.sets}
              </b>
              <b>
                LEG {p.legs}/{s.legs}
              </b>
              {!minimal && (
                <>
                  <b>AVG {p.average == null ? "—" : average.format(p.average)}</b>
                  {p.f9 != null && <b>F9 {average.format(p.f9)}</b>}
                  {p.co != null && <b>CO {percent.format(p.co / 100)}</b>}
                </>
              )}
            </div>
            {detail && (
              <div className="metrics">
                <b>100+ {p.tons ?? "—"}</b>
                <b>140+ {p.big ?? "—"}</b>
                <b>180 {p.maxima ?? "—"}</b>
                <b>CO ↑ {p.highest ?? "—"}</b>
              </div>
            )}
          </article>
        ))}
      </section>
      <footer>
        {over || s.status !== "active" ? (
          <h1>{note}</h1>
        ) : (
          <>
            <div className="visit">
              <div className="caption">
                {note || t("VISIT", "RUNDA")} {!note && <b>{s.total}</b>}
                {s.previous && !note && (
                  <span>
                    {" "}
                    · {t("LAST", "PRETHODNA")} {s.previous.total}
                  </span>
                )}
              </div>
              <div className="tiles">
                {[0, 1, 2].map((i) => (
                  <strong
                    key={i}
                    className={
                      s.darts[i] ? "hit" : s.darts.length === i ? "next" : ""
                    }
                  >
                    {s.darts[i] === "MISS" ? t("MISS", "PROMAŠAJ") : s.darts[i] || "—"}
                  </strong>
                ))}
              </div>
            </div>
            {route.length > 0 && pref.route !== false && (
              <div className="route">
                <div className="caption">CHECKOUT</div>
                <div className="tiles">
                  {route.map((label, i) => (
                    <strong
                      key={i}
                      style={{
                        background: colors[route.indexOf(label)],
                        color: "#081218",
                      }}
                    >
                      <small>{i + 1}</small>
                      {label}
                    </strong>
                  ))}
                </div>
              </div>
            )}
            {board && <Board route={route} />}
            {showHeat && (
              <div className="live-heat">
                <Board route={[]} heat={heat} />
                <small>
                  {peakHit
                    ? labelFor(peakHit[0]) + " × " + peakHit[1]
                    : t("MISS", "PROMAŠAJ") + " × " + heat["1"]}
                </small>
              </div>
            )}
          </>
        )}
      </footer>
    </main>
  );
}
function Display() {
  const [data, set] = useState<Screen>({}),
    [last, seen] = useState(0),
    [online, status] = useState(false);
  useEffect(() => {
    let stop = false,
      socket: WebSocket | undefined,
      timer: number,
      watch: number,
      backoff = 500;
    const again = (ms: number) => {
      clearTimeout(timer);
      if (!stop) timer = window.setTimeout(connect, ms);
    };
    function receive(d: Screen) {
      if (stop) return;
      if (d.revoked) {
        set({});
        socket?.close();
        again(150);
        return;
      }
      set(d);
      seen(Date.now());
      status(true);
      clearTimeout(watch);
      watch = window.setTimeout(() => {
        status(false);
        socket?.close();
        again(300);
      }, 13000);
    }
    async function connect() {
      if (stop) return;
      try {
        let res = await request("screen");
        if (stop) return;
        if (res.revoked) res = await request("displays", {});
        if (stop) return;
        receive(res);
        if (!window.WebSocket) {
          again(1500);
          return;
        }
        socket = new WebSocket(
          location.origin.replace(/^http/, "ws") + api + "ws/display",
        );
        socket.onmessage = (e) => {
          backoff = 500;
          receive(JSON.parse(e.data));
        };
        socket.onclose = () => {
          if (!stop) {
            status(false);
            again(backoff + Math.random() * 300);
            backoff = Math.min(5000, backoff * 2);
          }
        };
      } catch {
        status(false);
        again(2000);
      }
    }
    connect();
    return () => {
      stop = true;
      clearTimeout(timer);
      clearTimeout(watch);
      socket?.close();
    };
  }, []);
  const sr = data.settings?.language === "sr" ||
    (!data.settings?.language && navigator.language.toLowerCase().startsWith("sr"));
  const url = location.origin + "/darts/?controller#" + data.code;
  return (
    <div
      lang={sr ? "sr-Latn" : "en"}
      onDoubleClick={() =>
        document.documentElement.requestFullscreen?.().catch(() => {})
      }
    >
      <ScreenTools
        paired={!!data.state}
        sr={sr}
      />
      {data.state?.status === "waiting" ? (
        <main className="pair">
          <Logo />
          {sr ? "Čekanje partije" : "Waiting for match"}
        </main>
      ) : data.state ? (
        <Score s={data.state} pref={data.settings} online={online} />
      ) : (
        <main className="pair">
          <Logo />
          {data.code && (
            <>
              <QRCodeSVG
                size={224}
                style={{
                  width: "31vmin",
                  height: "31vmin",
                  padding: "1.5vmin",
                  background: "white",
                  borderRadius: "2vmin",
                }}
                value={url}
              />
              <h1>
                {data.code.slice(0, 3)} {data.code.slice(3)}
              </h1>
              <div>{sr ? "Poveži TV" : "Connect to TV"}</div>
              <span>{location.host}/darts/?controller</span>
            </>
          )}
        </main>
      )}
      {data.state && (
        <Signals
          id={data.state.matchId}
          rev={data.state.revision}
          enabled={data.settings?.sound === true}
          online={online}
          sr={sr}
          signal={
            ["leg", "set", "completed"].includes(data.state.status) ||
            ["leg.completed", "set.completed"].includes(data.state.event)
              ? "win"
              : data.state.event === "bust.detected"
                ? "bust"
                : data.state.previous?.total === 180
                  ? "180"
                  : ""
          }
        />
      )}
      {!online && (
        <aside>
          {sr ? "Ponovno povezivanje…" : "Reconnecting…"}{" "}
          {last ? new Date(last).toLocaleTimeString() : ""}
        </aside>
      )}
    </div>
  );
}
type Result = {
  id: string;
  updated_at: string;
  winner: number;
  players: (Player & { points: number; thrown: number })[];
};
type Device = { id: string; device: string; deadline: string };
type Report = {
  heat?: Heat;
  mode: string;
  player: string;
  name: string;
  count: number;
  metrics: Record<string, number>;
  trend: string;
  history: number[];
  targets: { target: string; hits: number; attempts: number }[];
};
function AdvancedStats({
  run,
}: {
  run: (fn: () => Promise<void>) => Promise<void>;
}) {
  const [rows, set] = useState<Report[]>([]);
  const [days, period] = useState(0);
  const [selection, choose] = useState("");
  const [loaded, ready] = useState(false);
  const key = (r: Report) => r.mode + "/" + r.player;
  const row = rows.find((r) => key(r) === selection) ?? rows[0];
  const values = row?.history ?? [];
  const min = Math.min(...values),
    range = Math.max(...values) - min;
  const points = values.map((v, i) => [
    8 + (i * 384) / Math.max(values.length - 1, 1),
    range ? 92 - ((v - min) * 84) / range : 50,
  ]);
  return (
    <details className="reports">
      <summary>All modes · Napredna statistika</summary>
      <select
        aria-label="Statistics period"
        value={days}
        onChange={(e) => {
          period(+e.target.value);
          set([]);
          ready(false);
        }}
      >
        <option value={0}>All time</option>
        {[7, 30, 90, 365].map((n) => (
          <option key={n} value={n}>
            {n} days
          </option>
        ))}
      </select>
      <button
        onClick={() =>
          run(async () => {
            const data = await request("statistics/modes?days=" + days);
            set(data);
            ready(true);
          })
        }
      >
        Load statistics
      </button>
      {loaded && !row && <p>No completed matches in this period.</p>}
      {row && (
        <>
          <select
            aria-label="Mode and player"
            value={key(row)}
            onChange={(e) => choose(e.target.value)}
          >
            {rows.map((r) => (
              <option key={key(r)} value={key(r)}>
                {r.mode} · {r.name} ·{" "}
                {r.player.startsWith("name/")
                  ? "by name"
                  : r.player.slice(0, 6)}
              </option>
            ))}
          </select>
          <h3>
            {row.mode} · {row.name} · {row.count}
          </h3>
          {row.mode === "X01" && (
            <HeatReport key={key(row)} heat={row.heat ?? {}} />
          )}
          <dl>
            {Object.entries(row.metrics).map(([k, v]) => (
              <div key={k}>
                <dt>{k}</dt>
                <dd>{v}</dd>
              </div>
            ))}
          </dl>
          {values.length > 0 && (
            <figure>
              <figcaption>
                {row.trend} · last {values.length}
              </figcaption>
              <svg
                viewBox="0 0 400 100"
                role="img"
                aria-label={row.trend + " " + values.join(", ")}
              >
                <polyline
                  points={points.map((p) => p.join(",")).join(" ")}
                  fill="none"
                  stroke="#3adeaa"
                  strokeWidth="2"
                />
                {points.map(([x, y], i) => (
                  <circle key={i} cx={x} cy={y} r="3.5" fill="#fff">
                    <title>{values[i]}</title>
                  </circle>
                ))}
              </svg>
            </figure>
          )}
          {row.targets.length > 0 && (
            <>
              <h3>Target success · Uspešnost po cilju</h3>
              <div className="target-grid">
                {row.targets.map((t) => {
                  const rate = t.hits / t.attempts;
                  return (
                    <div
                      key={t.target}
                      className={
                        rate >= 0.7 ? "strong" : rate >= 0.4 ? "mid" : "low"
                      }
                    >
                      <b>
                        {t.target === "25" && row.mode !== "Checkout Practice"
                          ? "Bull"
                          : t.target}
                      </b>
                      <strong>{Math.floor(rate * 100)}%</strong>
                      <small>
                        {t.hits} / {t.attempts}
                      </small>
                      <progress
                        aria-label={t.target}
                        value={t.hits}
                        max={t.attempts}
                      />
                    </div>
                  );
                })}
              </div>
              <small>Red &lt; 40% · Amber 40–69% · Green ≥ 70%</small>
            </>
          )}
        </>
      )}
    </details>
  );
}

function AccountTools({
  run,
}: {
  run: (fn: () => Promise<void>) => Promise<void>;
}) {
  const [results, setResults] = useState<Result[]>([]);
  const [devices, setDevices] = useState<Device[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [filter, setFilter] = useState("");
  const refresh = async () => {
    setResults(await request("statistics"));
    setDevices(await request("devices"));
    setLoaded(true);
  };
  const names = Array.from(
    new Set(results.flatMap((r) => r.players.map((p) => p.name))),
  ).sort();
  const matches = results.filter((r) =>
    r.players.some((p) => p.name === filter),
  );
  const totals = matches
    .flatMap((r) => r.players)
    .filter((p) => p.name === filter);
  const darts = totals.reduce((sum, p) => sum + p.thrown, 0);
  const points = totals.reduce((sum, p) => sum + p.points, 0);
  const wins = matches.filter(
    (r) => r.players[r.winner]?.name === filter,
  ).length;
  return (
    <details className="account-tools">
      <summary>Statistics &amp; sessions · Statistika i sesije</summary>
      <button onClick={() => run(refresh)}>Refresh overview</button>
      {loaded && (
        <>
          <h3>Completed web X01 · {results.length} / 100</h3>
          <select
            aria-label="Filter by player name"
            value={filter}
            onChange={(e) => setFilter(e.target.value)}
          >
            <option value="">All players</option>
            {names.map((n) => (
              <option key={n}>{n}</option>
            ))}
          </select>
          {filter && (
            <p>
              By name · {wins}/{matches.length} wins · AVG{" "}
              {darts ? ((3 * points) / darts).toFixed(2) : "—"} ·{" "}
              {totals.reduce((sum, p) => sum + (p.maxima ?? 0), 0)} × 180
            </p>
          )}
          {(filter ? matches : results).map((r) => (
            <details key={r.id}>
              <summary>
                {new Date(r.updated_at).toLocaleString()} · 🏆{" "}
                {r.players[r.winner]?.name}
              </summary>
              {r.players.map((p, i) => (
                <p key={i}>
                  {p.name} · AVG {p.average?.toFixed(2) ?? "—"} · F9{" "}
                  {p.f9?.toFixed(2) ?? "—"} · High {p.highest ?? "—"} ·{" "}
                  {p.thrown} darts
                </p>
              ))}
            </details>
          ))}
          <h3>Active sessions · {devices.length}</h3>
          {devices.map((d) => (
            <div key={d.id}>
              Device {d.device.slice(0, 8)} ·{" "}
              {new Date(d.deadline).toLocaleString()}
              <button
                onClick={() => {
                  if (
                    window.confirm(
                      "Revoke session and disconnect its TVs? This may sign you out.",
                    )
                  )
                    run(async () => {
                      await request("devices/" + d.id, undefined, "DELETE");
                      await refresh();
                    });
                }}
              >
                Revoke · {d.id.slice(0, 8)}
              </button>
            </div>
          ))}
        </>
      )}
    </details>
  );
}

type Profile = {
  id: string;
  revision: number;
  payload: { name: string; [field: string]: unknown };
};

function ProfileEditor({
  profiles,
  run,
}: {
  profiles: Profile[];
  run: (fn: () => Promise<void>) => Promise<void>;
}) {
  const [draft, setDraft] = useState<Profile>();
  const [name, setName] = useState("");
  const [operation, setOperation] = useState("");
  const current = profiles.find((p) => p.id === draft?.id);
  const changed =
    draft && draft.revision > 0 && current?.revision !== draft.revision;
  function edit(row?: Profile) {
    setOperation(uuid());
    setName(row?.payload.name ?? "");
    setDraft(row);
  }
  function submit(remove: boolean) {
    if (!draft || changed) return;
    if (
      remove &&
      !window.confirm("Delete this MiniHub profile? / Obrisati MiniHub profil?")
    )
      return;
    const payload = remove ? null : { ...draft.payload, name: name.trim() };
    run(async () => {
      await request("sync", [
        {
          kind: "profiles",
          id: draft.id,
          base: draft.revision,
          op: remove ? uuid() : operation,
          payload,
        },
      ]);
      edit();
    });
  }
  return (
    <details>
      <summary>Manage profiles · Uredi profile</summary>
      {!draft ? (
        <>
          <button
            onClick={() => {
              const id = uuid();
              edit({
                id,
                revision: 0,
                payload: {
                  id,
                  name: "",
                  colorIndex: 0,
                  createdAt: Date.now() / 1000 - 978307200,
                },
              });
            }}
          >
            New profile
          </button>
          {profiles.map((p) => (
            <button key={p.id} onClick={() => edit(p)}>
              Edit · {p.payload.name}
            </button>
          ))}
        </>
      ) : (
        <>
          <input
            aria-label="Profile name"
            maxLength={80}
            value={name}
            onChange={(e) => {
              setName(e.target.value);
              setOperation(uuid());
            }}
          />
          {changed ? (
            <div role="alert">
              Conflict · Konflikt — MiniHub:{" "}
              {current?.payload.name ?? "Deleted / Obrisano"}
              {current && (
                <button
                  onClick={() => {
                    setDraft(current);
                    setOperation(uuid());
                  }}
                >
                  Review my edit on latest version
                </button>
              )}
              <button onClick={() => edit()}>Keep server version</button>
            </div>
          ) : (
            <>
              <button disabled={!name.trim()} onClick={() => submit(false)}>
                Save profile
              </button>
              {draft.revision > 0 && (
                <button onClick={() => submit(true)}>Delete profile</button>
              )}
              <button onClick={() => edit()}>Cancel</button>
            </>
          )}
        </>
      )}
    </details>
  );
}

function Replay({
  game,
  run,
  select,
}: {
  game: Game;
  run: (fn: () => Promise<void>) => Promise<void>;
  select: (game: Game) => void;
}) {
  const [revision, choose] = useState(1);
  const [frame, show] = useState<Game>();
  const [id, reset] = useState(uuid);
  const path = "matches/" + game.matchId + "/revisions/" + revision;
  if (game.source === "apple") return null;
  return (
    <details>
      <summary>
        Replay · Pregled {game.source === "branch" && " · Practice"}
      </summary>
      <label>
        Revision {revision} / {game.revision}
        <input
          type="range"
          min="1"
          max={game.revision}
          value={revision}
          onChange={(e) => {
            choose(Number(e.target.value));
            show(undefined);
            reset(uuid());
          }}
        />
      </label>
      <button onClick={() => run(async () => show(await request(path)))}>
        View revision
      </button>
      {frame && (
        <>
          <p>
            {frame.players.map((p) => p.name + " · " + p.score).join(" / ")} ·{" "}
            {frame.darts.join(" ")} · {frame.checkout.join(" → ")}
          </p>
          {["active", "paused"].includes(frame.status) && (
            <button
              onClick={() => {
                if (
                  confirm(
                    "Open a separate practice match? The original and TV pairing stay unchanged.",
                  )
                ) {
                  run(async () =>
                    select(await request(path + "/branch", { id })),
                  );
                }
              }}
            >
              Practice from here
            </button>
          )}
        </>
      )}
    </details>
  );
}

function Controller() {
  const [games, list] = useState<Game[]>([]),
    [s, select] = useState<Game>(),
    [code, type] = useState(location.hash.slice(1)),
    [login, ready] = useState(false),
    [busy, lock] = useState(false),
    [err, error] = useState(""),
    [profiles, people] = useState<Profile[]>([]),
    [game, format] = useState(501),
    [doubleOut, rules] = useState(true),
    [legs, length] = useState(2),
    [names, edit] = useState("Ana, Marko"),
    [m, multi] = useState(1),
    [screens, show] = useState<
      { id: string; match: string; settings: Settings }[]
    >([]);
  async function load() {
    const rows = await request("matches");
    list(rows);
    people(await request("profiles"));
    show(await request("displays"));
    ready(true);
    select(
      (old) => rows.find((r: Game) => r.matchId === old?.matchId) ?? rows[0],
    );
  }
  useEffect(() => {
    history.replaceState(null, "", location.pathname + location.search);
    load().catch(() => ready(false));
  }, []);
  async function run(fn: () => Promise<any>) {
    if (busy) return;
    lock(true);
    error("");
    try {
      await fn();
      await load();
    } catch (e) {
      error(String(e));
      await load().catch(() => ready(false));
    } finally {
      lock(false);
    }
  }
  function move(
    kind: string,
    value = 0,
    multiplier = 1,
    used = 3,
    double = false,
  ) {
    run(async () => {
      select(
        await request("matches/" + s!.matchId + "/events", {
          base: s!.revision,
          op: uuid(),
          action: { kind, value, multiplier, used, double },
        }),
      );
      multi(1);
    });
  }
  return (
    <main className="controller">
      <Logo />
      <p role="alert">{err}</p>
      <fieldset disabled={busy}>
        {!login ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              const f = new FormData(e.currentTarget);
              const method = (e.nativeEvent as SubmitEvent).submitter?.id;
              run(() => request("auth/" + method, Object.fromEntries(f)));
            }}
          >
            <h2>Controller · Kontroler</h2>
            <input required placeholder="Username / Ime" name="name" />
            <input
              required
              name="password"
              type="password"
              minLength={12}
              placeholder="Password / Lozinka (12+)"
            />
            <button id="login">Sign in</button>
            <button id="register">Register</button>
          </form>
        ) : (
          <>
            <div>
              <button
                onClick={() =>
                  run(async () => {
                    await request("sessions/logout", {});
                    location.reload();
                  })
                }
              >
                Sign out
              </button>
              <select
                aria-label="Game"
                value={game}
                onChange={(e) => format(+e.target.value)}
              >
                {[301, 501, 701].map((n) => (
                  <option key={n}>{n}</option>
                ))}
              </select>
              <label>
                Legs
                <select value={legs} onChange={(e) => length(+e.target.value)}>
                  {[1, 2, 3].map((n) => (
                    <option key={n}>{n}</option>
                  ))}
                </select>
              </label>
              <label>
                <input
                  type="checkbox"
                  checked={doubleOut}
                  onChange={(e) => rules(e.target.checked)}
                />{" "}
                Double out
              </label>
            </div>
            <AdvancedStats run={run} />
            <AccountTools run={run} />
            <ProfileEditor profiles={profiles} run={run} />
            {profiles.length > 0 && (
              <details>
                <summary>Profiles</summary>
                {profiles.map((p) => (
                  <button
                    key={p.id}
                    onClick={() =>
                      edit((names ? names + ", " : "") + p.payload.name)
                    }
                  >
                    {p.payload.name}
                  </button>
                ))}
              </details>
            )}
            <input
              value={names}
              onChange={(e) => edit(e.target.value)}
              aria-label="Players"
            />
            <button
              onClick={() =>
                run(async () =>
                  select(
                    await request("matches", {
                      names: names.split(","),
                      game,
                      doubleOut,
                      legs,
                    }),
                  ),
                )
              }
            >
              + {game}
            </button>
            {s && (
              <>
                <Replay key={s.matchId} game={s} run={run} select={select} />
                <select
                  aria-label="Match"
                  value={s.matchId}
                  onChange={(e) =>
                    select(games.find((g) => g.matchId === e.target.value))
                  }
                >
                  {games.map((g) => (
                    <option key={g.matchId} value={g.matchId}>
                      {g.players.map((p) => p.name).join(" / ")} · {g.revision}{" "}
                      · {g.matchId.slice(0, 5)}
                    </option>
                  ))}
                </select>
                <div>
                  <input
                    placeholder="TV code"
                    inputMode="numeric"
                    maxLength={6}
                    value={code}
                    onChange={(e) => type(e.target.value)}
                  />
                  <button
                    onClick={() =>
                      run(() => request("displays/pair/" + s.matchId, { code }))
                    }
                  >
                    Connect to TV
                  </button>
                </div>
                {screens.map((d) => (
                  <div key={d.id}>
                    TV {d.id.slice(0, 5)}
                    <select
                      aria-label="Display mode"
                      value={d.settings.mode ?? "checkout"}
                      onChange={(e) =>
                        run(() =>
                          request(
                            "displays/" + d.id + "/" + s.matchId,
                            { ...d.settings, mode: e.target.value },
                            "PUT",
                          ),
                        )
                      }
                    >
                      {[
                        "checkout",
                        "classic",
                        "minimal",
                        "statistics",
                        "tournament",
                      ].map((x) => (
                        <option key={x}>{x}</option>
                      ))}
                    </select>
                    <details>
                      <summary>TV settings</summary>
                      <form
                        onSubmit={(e) => {
                          e.preventDefault();
                          const f = new FormData(e.currentTarget);
                          run(() =>
                            request(
                              "displays/" + d.id + "/" + s.matchId,
                              {
                                ...d.settings,
                                safe: Number(f.get("safe")),
                                scale: Number(f.get("scale")),
                                board: f.has("board"),
                                route: f.has("route"),
                                clock: f.has("clock"),
                                animation: f.has("animation"),
                                heatmap: f.has("heatmap"),
                                sound: f.has("sound"),
                                language: f.get("language"),
                              },
                              "PUT",
                            ),
                          );
                        }}
                      >
                        <label>
                          Safe area (%)
                          <input
                            name="safe"
                            type="number"
                            min="0"
                            max="8"
                            defaultValue={d.settings.safe ?? 3}
                          />
                        </label>
                        <label>
                          Scale
                          <input
                            name="scale"
                            type="number"
                            min=".75"
                            max="1.1"
                            step=".05"
                            defaultValue={d.settings.scale ?? 1}
                          />
                        </label>
                        <label>
                          <input
                            type="checkbox"
                            name="board"
                            defaultChecked={d.settings.board !== false}
                          />
                          Board
                        </label>
                        <label>
                          <input
                            type="checkbox"
                            name="route"
                            defaultChecked={d.settings.route !== false}
                          />
                          Checkout text
                        </label>
                        <select
                          name="language"
                          defaultValue={d.settings.language ?? "en"}
                        >
                          <option value="en">English</option>
                          <option value="sr">Srpski</option>
                        </select>
                        {(
                          ["heatmap", "clock", "sound", "animation"] as const
                        ).map((k) => (
                          <label key={k}>
                            <input
                              name={k}
                              type="checkbox"
                              defaultChecked={
                                d.settings[k] ?? k === "animation"
                              }
                            />
                            {
                              {
                                heatmap: "X01 hit map",
                                clock: "Clock",
                                sound: "Sound cues",
                                animation: "Score animation",
                              }[k]
                            }
                          </label>
                        ))}
                        <button>Apply</button>
                      </form>
                    </details>
                    <button
                      onClick={() =>
                        run(() =>
                          request(
                            "displays/" + d.id + "/" + s.matchId,
                            d.settings,
                            "PUT",
                          ),
                        )
                      }
                    >
                      Show match
                    </button>
                    <button
                      onClick={() =>
                        run(() =>
                          request("displays/" + d.id, undefined, "DELETE"),
                        )
                      }
                    >
                      Disconnect
                    </button>
                  </div>
                ))}
                {s.status === "completed" && (
                  <button
                    onClick={() =>
                      run(async () => {
                        const next = await request("matches", {
                          names: s.players.map((p) => p.name),
                          game: s.game,
                          legs: s.legs,
                          sets: s.sets,
                          doubleOut: s.doubleOut,
                        });
                        for (const d of screens)
                          if (d.match === s.matchId)
                            await request(
                              "displays/" + d.id + "/" + next.matchId,
                              d.settings,
                              "PUT",
                            );
                        select(next);
                      })
                    }
                  >
                    Rematch
                  </button>
                )}
                <h2>
                  {s.players.map((p, i) => (
                    <span key={i} className={s.active === i ? "green" : ""}>
                      {" "}
                      {p.name} {p.score}{" "}
                    </span>
                  ))}
                </h2>
                <p>
                  {s.status} · {s.darts.join(" ")} · {s.checkout.join(" → ")}
                </p>
                {["Single", "Double", "Triple"].map((label, i) => (
                  <button
                    key={i}
                    className={m === i + 1 ? "hit" : ""}
                    onClick={() => multi(i + 1)}
                  >
                    {label}
                  </button>
                ))}
                <div className="pad">
                  {Array.from({ length: 20 }, (_, i) => (
                    <button key={i} onClick={() => move("dart", i + 1, m)}>
                      {i + 1}
                    </button>
                  ))}
                </div>
                <button onClick={() => move("dart", 0)}>Miss</button>
                <button onClick={() => move("dart", 25)}>25</button>
                <button onClick={() => move("dart", 25, 2)}>Bull</button>
                <button onClick={() => move("undo")}>Undo</button>
                <button
                  onClick={() =>
                    move(s.status === "paused" ? "resume" : "pause")
                  }
                >
                  {s.status === "paused" ? "Resume" : "Pause"}
                </button>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    const f = new FormData(e.currentTarget);
                    move(
                      String(f.get("input")),
                      Number(f.get("total")),
                      1,
                      Number(f.get("used")),
                      f.has("double"),
                    );
                  }}
                >
                  <select name="input">
                    <option value="visit">Total</option>
                    <option value="remaining">Remaining</option>
                  </select>
                  <input
                    name="total"
                    type="number"
                    min="0"
                    max="701"
                    required
                  />
                  <label>
                    Darts
                    <select name="used" defaultValue="3">
                      {[1, 2, 3].map((n) => (
                        <option key={n}>{n}</option>
                      ))}
                    </select>
                  </label>
                  <label>
                    <input type="checkbox" name="double" />
                    Double finish
                  </label>
                  <button>Visit</button>
                </form>
              </>
            )}
          </>
        )}
      </fieldset>
    </main>
  );
}
function uuid() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  return Array.from(
    bytes,
    (v, i) =>
      ([4, 6, 8, 10].includes(i) ? "-" : "") + v.toString(16).padStart(2, "0"),
  ).join("");
}
createRoot(document.getElementById("root")!).render(
  location.search.includes("controller") ? <Controller /> : <Display />,
);
