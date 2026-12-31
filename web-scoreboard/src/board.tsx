const order = [
  20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5,
];
export const colors = ["#ffdc55", "#52ecff", "#ff8bc4"];
function point(angle: number, r: number) {
  const rad = (angle * Math.PI) / 180;
  return [r * Math.sin(rad), -r * Math.cos(rad)];
}
function sector(i: number, r: number, R: number) {
  const a = i * 18 - 9,
    b = a + 18;
  return [
    "M",
    ...point(a, r),
    "L",
    ...point(a, R),
    "A",
    R,
    R,
    0,
    0,
    1,
    ...point(b, R),
    "L",
    ...point(b, r),
    "A",
    r,
    r,
    0,
    0,
    0,
    ...point(a, r),
    "Z",
  ].join(" ");
}
export function Board({ route }: { route: string[] }) {
  function mark(label: string, base: string) {
    return colors[route.indexOf(label)] || base;
  }
  return (
    <svg
      className="board"
      viewBox="-232 -232 464 464"
      role="img"
      aria-label={route.join(" → ")}
    >
      <circle r="209" fill="#080e13" stroke="#48535c" strokeWidth="2" />
      {order.map((n, i) => {
        const dark = i % 2 === 0;
        const fill = dark ? "#202d36" : "#818d90";
        const [x, y] = point(i * 18, 188);
        return (
          <g key={n}>
            {(
              [
                ["S", 16, 99],
                ["T", 99, 107],
                ["S", 107, 162],
                ["D", 162, 170],
              ] as const
            ).map(([m, r, R]) => (
              <path
                key={r}
                data-field={m + n}
                d={sector(i, r, R)}
                fill={mark(
                  m + n,
                  m === "S" ? fill : dark ? "#702831" : "#205344",
                )}
                stroke="#10161b"
                strokeWidth=".8"
              />
            ))}
            <text
              x={x}
              y={y + 7}
              fill="white"
              fontWeight="700"
              fontSize="21"
              textAnchor="middle"
            >
              {n}
            </text>
          </g>
        );
      })}
      <circle r="16" fill={mark("25", "#205344")} />
      <circle r="6.35" fill={mark("Bull", "#702831")} />
      {Array.from(new Set(route)).map((t) => {
        const bull = t === "Bull" || t === "25";
        const angle = bull ? 90 : order.indexOf(Number(t.slice(1))) * 18;
        const [x, y] = point(
          angle,
          bull ? 49 : t.startsWith("T") ? 133 : t.startsWith("D") ? 147 : 72,
        );
        const [tx, ty] = point(
          angle,
          bull
            ? t === "25"
              ? 11
              : 0
            : t.startsWith("T")
              ? 103
              : t.startsWith("D")
                ? 166
                : 94,
        );
        const label = route
          .map((v, i) => (v === t ? i + 1 : null))
          .filter(Boolean)
          .join(",");
        const w = label.length === 1 ? 28 : 48;
        return (
          <g key={t}>
            <line
              x1={x}
              y1={y}
              x2={tx}
              y2={ty}
              stroke={mark(t, "white")}
              strokeWidth="3"
            />
            <rect
              x={x - w / 2}
              y={y - 14}
              width={w}
              height="28"
              rx="14"
              fill={mark(t, "white")}
              stroke="#05090c"
              strokeWidth="2"
            />
            <text
              x={x}
              y={y + 7}
              textAnchor="middle"
              fontSize="20"
              fontWeight="900"
            >
              {label}
            </text>
          </g>
        );
      })}
    </svg>
  );
}
