import { useEffect, useState, useRef } from "react";

export function Clock() {
  const [now, set] = useState(() => new Date());
  useEffect(() => {
    const timer = window.setInterval(() => set(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);
  return (
    <time className="tvclock">
      {now.toLocaleTimeString([], {
        hour: "2-digit",
        minute: "2-digit",
        hour12: false,
      })}
    </time>
  );
}

export function Signals({
  id,
  rev,
  enabled,
  signal,
  online,
  sr,
}: {
  id: string;
  rev: number;
  enabled: boolean;
  signal: string;
  online: boolean;
  sr: boolean;
}) {
  const [audio, setAudio] = useState<AudioContext>();
  const last = useRef({ id, rev, signal, online });
  useEffect(() => {
    if (!enabled) setAudio(undefined);
  }, [enabled]);
  useEffect(
    () => () => {
      void audio?.close();
    },
    [audio],
  );
  useEffect(() => {
    const old = last.current;
    last.current = { id, rev, signal, online };
    if (
      !audio ||
      !enabled ||
      !online ||
      !old.online ||
      id !== old.id ||
      rev <= old.rev ||
      !signal ||
      old.signal === signal ||
      audio.state !== "running"
    )
      return;
    const oscillator = audio.createOscillator(),
      gain = audio.createGain(),
      start = audio.currentTime;
    oscillator.frequency.value =
      signal === "bust" ? 185 : signal === "win" ? 880 : 660;
    gain.gain.setValueAtTime(0.001, start);
    gain.gain.exponentialRampToValueAtTime(0.09, start + 0.02);
    gain.gain.exponentialRampToValueAtTime(0.001, start + 0.33);
    oscillator.connect(gain).connect(audio.destination);
    oscillator.start(start);
    oscillator.stop(start + 0.35);
  }, [audio, id, rev, enabled, signal, online]);
  if (!enabled || !window.AudioContext) return null;
  return (
    <button
      className="tv-sound"
      aria-pressed={!!audio}
      onClick={async () => {
        if (audio) {
          setAudio(undefined);
          return;
        }
        const ctx = new AudioContext();
        try {
          await ctx.resume();
          setAudio(ctx);
        } catch {
          await ctx.close();
        }
      }}
    >
      {audio ? "♫" : sr ? "Uključi zvuk" : "Enable sound"}
    </button>
  );
}

export function ScreenTools({ paired, sr }: { paired: boolean; sr: boolean }) {
  const [fullscreen, setFull] = useState(!!document.fullscreenElement);
  const [awake, want] = useState(false);
  const [held, hold] = useState(false);
  const [message, setMessage] = useState("");
  const [visible, reveal] = useState(!paired);
  useEffect(() => {
    const update = () => setFull(!!document.fullscreenElement);
    const show = (e: KeyboardEvent) => {
      if (e.key.toLowerCase() === "k" || e.key === "Enter") reveal(true);
    };
    document.addEventListener("fullscreenchange", update);
    document.addEventListener("keydown", show);
    return () => {
      document.removeEventListener("fullscreenchange", update);
      document.removeEventListener("keydown", show);
    };
  }, []);
  useEffect(() => {
    if (!visible || !paired) return;
    const t = setTimeout(() => reveal(false), 4500);
    return () => clearTimeout(t);
  }, [visible, paired, fullscreen, held]);
  useEffect(() => {
    if (!awake) return;
    let stopped = false,
      lock: WakeLockSentinel | undefined,
      pending = false;
    async function acquire() {
      if (stopped || pending || document.hidden || (lock && !lock.released))
        return;
      pending = true;
      try {
        const next = await navigator.wakeLock.request("screen");
        if (stopped) {
          await next.release();
          return;
        }
        lock = next;
        hold(true);
        next.addEventListener("release", () => {
          if (!stopped && next === lock) hold(false);
        });
      } catch {
        if (!stopped) {
          setMessage(sr ? "Ekran može da se ugasi" : "Screen may sleep");
          want(false);
        }
      } finally {
        pending = false;
      }
    }
    void acquire();
    document.addEventListener("visibilitychange", acquire);
    return () => {
      stopped = true;
      document.removeEventListener("visibilitychange", acquire);
      void lock?.release().catch(() => {});
      hold(false);
    };
  }, [awake, sr]);
  if (!document.fullscreenEnabled && !navigator.wakeLock) return null;
  return (
    <div
      className={"screen-tools " + (!paired || visible ? "shown" : "")}
      onFocus={() => reveal(true)}
      onPointerEnter={() => reveal(true)}
      onDoubleClick={(e) => e.stopPropagation()}
    >
      {document.fullscreenEnabled && (
        <button
          aria-label="Fullscreen"
          aria-pressed={fullscreen}
          onClick={async () => {
            setMessage("");
            try {
              if (document.fullscreenElement) await document.exitFullscreen();
              else await document.documentElement.requestFullscreen();
            } catch {
              setMessage(
                sr ? "Puni ekran nije dostupan" : "Fullscreen unavailable",
              );
            }
          }}
        >
          {fullscreen ? "↙" : "⛶"} {sr ? "Ceo ekran" : "Fullscreen"}
        </button>
      )}
      {navigator.wakeLock && (
        <button
          aria-label="Keep awake"
          aria-pressed={held}
          onClick={() => {
            setMessage("");
            want(!awake);
          }}
        >
          {held ? "●" : "○"} {sr ? "Održi ekran budnim" : "Keep awake"}
        </button>
      )}
      {message && <span role="status">{message}</span>}
    </div>
  );
}
