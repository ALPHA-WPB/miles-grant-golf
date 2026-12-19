import { useEffect, useState } from "react";

/** "‹ Hole 1 · Par 5 ›" arrows: they flash gently in turn every 1.5 s so it's clear you can step between holes. */
export function useArrowTick() {
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) return;
    const id = setInterval(() => setTick(t => (t + 1) % 2), 1500);
    return () => clearInterval(id);
  }, []);
  return tick;
}
