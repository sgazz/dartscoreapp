import { Clock } from "./features";
import { Board } from "./board";
export type ModeFrame = {
  mode: string;
  performance?: { darts: number; hits: number; marks: number; eliminations: number; best: number; count: number }[] | null;
  names: string[];
  scores: number[];
  active: number;
  winner: number | null;
  target: number;
  darts: number;
  total: number;
  value: number;
  marks: number[][];
  rounds: string[][][];
};
export function Modes({
  b,
  route,
  sr,
  online,
  clock,
  statistics,
}: {
  b: ModeFrame;
  route: string[];
  sr: boolean;
  online: boolean;
  clock?: boolean;
  statistics?: boolean;
}) {
  const t = (a: string, c: string) => (sr ? c : a);
  const practice = ["Around", "Bob’s 27", "Checkout"].includes(b.mode);
  const podium = b.winner != null ? b.names[b.winner] : null;
  const detail = (i: number) => {
    const p = b.performance?.[i];
    if (!p) return null;
    const accuracy = p.darts ? Math.round(100 * p.hits / p.darts) + "%" : "—";
    return <div className="mode-detail">
      {b.mode === "Highscore" ? <>
        <div>AVG {p.count ? (b.scores[i] / p.count).toFixed(1) : "—"}</div>
        <div>{t("BEST", "NAJBOLJA")} {p.count ? p.best : "—"}</div>
      </> : <>
        {b.mode === "Cricket" && <div>MPR {p.darts ? (3 * p.marks / p.darts).toFixed(2) : "—"}</div>}
        {b.mode === "Killer" && <div>{t("OUT", "ELIM.")} {p.eliminations}</div>}
        <div>{p.hits}/{p.darts} · {accuracy}</div>
      </>}
    </div>;
  };
  const show = statistics || podium != null;
  const caption =
    b.mode === "Highscore"
      ? t("ROUND", "RUNDA") + " " + b.target + " / " + b.total
      : b.mode === "Shanghai"
        ? t("TARGET", "CILJ") + " " + b.target + " · " + b.darts + "/3"
        : b.mode === "Cup"
          ? t("BRACKET", "KOSTUR")
          : practice
            ? b.names[0]
            : t("DART", "STRELICA") + " " + Math.min(b.darts + 1, 3) + "/3";
  return (
    <main className="other">
      <header>
        <b className="logo">
          ◎ DARTSCORE <b>ULTIMA</b>
        </b>
        {clock && <Clock />}
        <b>{b.mode}</b>
        <b className={online ? "green" : "red"}>
          {online ? t("LIVE", "UŽIVO") : t("OFFLINE", "BEZ VEZE")}
        </b>
      </header>
      <h2>{caption}</h2>
      {practice ? (
        <div className="practice">
          <div>
            <strong>{b.scores[0]}</strong>
            <p>{route.join(" → ")}</p>
            <p>
              {b.mode === "Checkout"
                ? b.value +
                  " / " +
                  b.total +
                  (b.total
                    ? " · " + Math.round((100 * b.value) / b.total) + "%"
                    : "")
                : t("HITS", "POGOCI") + " " + b.value + " / " + b.darts + (show && b.darts ? " · " + Math.round(100 * b.value / b.darts) + "%" : "")}
            </p>
          </div>
          {route.length > 0 && <Board route={route} />}
        </div>
      ) : b.mode === "Cup" ? (
        <section className="bracket">
          {b.rounds.map((r, i) => (
            <div
              key={i}
              style={{
                fontSize: Math.min(5, 25 / Math.max(1, r.length)) + "vmin",
              }}
            >
              {r.map(([a, c, w], j) => (
                <div key={j}>
                  <div className={a === w ? "green" : ""}>{a}</div>
                  <div className={c === w ? "green" : ""}>{c}</div>
                </div>
              ))}
            </div>
          ))}
        </section>
      ) : (
        <section className="lineup">
          {b.names.map((name, i) => (
            <article key={i} className={b.active === i ? "up" : ""}>
              <b>
                {i === b.active ? "▸ " : ""}
                {name}
              </b>
              <strong>{b.scores[i]}</strong>
              {show && detail(i)}
              {!(show && b.performance?.[i]) && b.mode === "Cricket" &&
                [20, 19, 18, 17, 16, 15, "Bull"].map((n, k) => (
                  <div className="marks" key={n}>
                    <b>{n}</b>
                    <b className="green">
                      {["—", "╱", "✕", "⊗"][b.marks[i]?.[k] ?? 0]}
                    </b>
                  </div>
                ))}
              {b.mode === "Shanghai" && i === b.active && (
                <div>
                  {["S", "D", "T"].map((x, j) => (
                    <span
                      key={j}
                      className={b.marks[0]?.includes(j + 1) ? "green" : ""}
                    >
                      {" "}
                      {x}{" "}
                    </span>
                  ))}
                </div>
              )}
              {b.mode === "Killer" && (
                <div>
                  #{b.marks[i]?.[0]} ·{" "}
                  {b.scores[i] === 0
                    ? "OUT"
                    : b.marks[i]?.[1] === 3
                      ? "KILLER"
                      : b.marks[i]?.[1] + "/3"}
                </div>
              )}
              {b.mode === "Highscore" && i === b.active && (
                <div>+ {b.value}</div>
              )}
            </article>
          ))}
        </section>
      )}
      <h2 className="green">
        {podium
          ? (practice ? t("COMPLETE", "ZAVRŠENO") : t("WINNER", "POBEDNIK")) +
            " · " +
            podium
          : ""}
      </h2>
    </main>
  );
}
