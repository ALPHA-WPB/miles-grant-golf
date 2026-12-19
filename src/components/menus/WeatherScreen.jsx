// Weather tab, like the iPhone app's: the next hours at the course, lightning, and the last hour of rain radar
// played as a loop over the satellite map around Miles Grant.
import { useEffect, useState } from "react";
import WeatherPanel from "../WeatherPanel";
import { Page, Card } from "./ui";

const LAT = 27.147, LNG = -80.179, Z = 8;
const tileXY = (lat, lng, z) => {
  const n = 2 ** z, r = lat * Math.PI / 180;
  return [(lng + 180) / 360 * n, (1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * n];
};

export function RadarLoop() {
  const [frames, setFrames] = useState(null);
  const [i, setI] = useState(0);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let dead = false;
    fetch("https://api.rainviewer.com/public/weather-maps.json").then(r => r.json())
      .then(d => { if (!dead) setFrames((d.radar?.past || []).slice(-7).map(f => ({ path: f.path, time: f.time }))); })
      .catch(() => { if (!dead) setFailed(true); });
    return () => { dead = true; };
  }, []);
  useEffect(() => {
    if (!frames?.length) return;
    const id = setInterval(() => setI(v => (v + 1) % frames.length), 700);
    return () => clearInterval(id);
  }, [frames]);

  // 3 x 3 tiles centred on the course, the course dot in the middle.
  const [fx, fy] = tileXY(LAT, LNG, Z);
  const cx = Math.floor(fx), cy = Math.floor(fy);
  const offX = (fx - cx + 1) / 3, offY = (fy - cy + 1) / 3;
  const tiles = [];
  for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) tiles.push([cx + dx, cy + dy]);
  const cell = (src, key, extra) => (
    <img key={key} src={src} alt="" draggable={false} onError={e => { e.currentTarget.style.visibility = "hidden"; }} style={{ width: "100%", height: "100%", display: "block", ...extra }} />
  );
  const grid = children => (
    <div style={{ position: "absolute", inset: 0, display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gridTemplateRows: "repeat(3, 1fr)",
      transform: `translate(${(0.5 - offX) * 100}%, ${(0.5 - offY) * 100}%)` }}>{children}</div>
  );
  const f = frames?.[i];
  return (
    <Card style={{ padding: 12 }}>
      <p className="mm-label" style={{ color: "#d4af37", margin: "0 0 8px" }}>Radar · last hour</p>
      <div style={{ position: "relative", width: "100%", aspectRatio: "1", overflow: "hidden", borderRadius: 14, background: "#10261a" }}>
        {grid(tiles.map(([x, y]) => cell(`https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${Z}/${y}/${x}`, `b${x}-${y}`, { filter: "brightness(0.8)" })))}
        {frames?.map((fr, k) => (
          <div key={fr.path} style={{ position: "absolute", inset: 0, opacity: k === i ? 0.8 : 0, transition: "opacity 0.25s" }}>
            {grid(tiles.map(([x, y]) => cell(`https://tilecache.rainviewer.com${fr.path}/256/${Z}/${x}/${y}/2/1_1.png`, `r${x}-${y}`)))}
          </div>
        ))}
        <div style={{ position: "absolute", left: "50%", top: "50%", width: 14, height: 14, margin: -7, borderRadius: "50%", background: "#d4af37", border: "2px solid #fff", boxShadow: "0 0 0 4px rgba(212,175,55,0.35)" }} />
        {f && <span style={{ position: "absolute", right: 8, bottom: 8, padding: "3px 8px", borderRadius: 8, background: "rgba(0,0,0,0.6)", font: "700 13px Inter,sans-serif", color: "#fff" }}>
          {new Date(f.time * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}
        </span>}
        {!frames && <span style={{ position: "absolute", inset: 0, display: "flex", alignItems: "center", justifyContent: "center", color: "#c8d8cc", font: "600 14px Inter,sans-serif" }}>
          {failed ? "Radar isn't available right now" : "Loading radar…"}
        </span>}
      </div>
      <p className="mm-note mm-muted" style={{ fontSize: 12 }}>The gold dot is the course. About 60 miles across.</p>
    </Card>
  );
}

export default function WeatherScreen({ onRadarOnMap }) {
  return (
    <Page>
      <h1 className="mm-h1" style={{ fontSize: 28, color: "#f0ead6" }}>Weather at the course</h1>
      <WeatherPanel page />
      <RadarLoop />
      {onRadarOnMap && <button type="button" className="mm-big" onClick={onRadarOnMap}>Show radar on the hole map</button>}
      <p className="mm-note mm-muted" style={{ textAlign: "center", fontSize: 12 }}>Forecast: Open-Meteo. Radar: RainViewer. Lightning: NOAA GOES satellite.</p>
    </Page>
  );
}
