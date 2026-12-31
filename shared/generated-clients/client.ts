export type Change = {
  op: string;
  kind: string;
  id: string;
  base: number;
  payload: Record<string, unknown> | null;
};
export type Delta = Omit<Change, "base"> & { revision: number; seq: number };
export type Snapshot = {
  matchId: string;
  revision: number;
  players: { name: string; score: number; heat?: Record<string, number> }[];
  checkout: string[];
  status: string;
};
export type ModeStats = {
  mode: string;
  player: string;
  name: string;
  count: number;
  metrics: Record<string, number>;
  trend: string;
  heat?: Record<string, number>;
  history: number[];
  targets: { target: string; hits: number; attempts: number }[];
};
export class MiniHub {
  statistics(days: 0 | 7 | 30 | 90 | 365 = 0) {
    return this.request<ModeStats[]>("statistics/modes?days=" + days);
  }
  private async request<T>(path: string, body?: unknown): Promise<T> {
    const response = await fetch("/api/v1/" + path, {
      credentials: "same-origin",
      method: body ? "POST" : "GET",
      headers: { "Content-Type": "application/json", "X-Dart-Client": "1" },
      body: JSON.stringify(body),
    });
    if (!response.ok) throw new Error("MiniHub HTTP " + response.status);
    return response.json();
  }
  login(name: string, password: string) {
    return this.request<{ account: string; session: string }>("auth/login", {
      name,
      password,
    });
  }
  live(id: string) {
    return this.request<Snapshot>(
      "matches/" + encodeURIComponent(id) + "/live",
    );
  }
  push(changes: Change[]) {
    return this.request<{ watermark: number }>("sync", changes);
  }
  pull(after: number) {
    return this.request<Delta[]>("sync?after=" + after);
  }
  send(
    id: string,
    base: number,
    op: string,
    action: {
      kind: string;
      value?: number;
      multiplier?: number;
      used?: number;
      double?: boolean;
    },
  ) {
    return this.request<Snapshot>(
      "matches/" + encodeURIComponent(id) + "/events",
      { base, op, action },
    );
  }
}
