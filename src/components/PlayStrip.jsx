// The Play screen's right-hand button strip, as in the iPhone app (PlayScreen.swift edgeStrip): Help, Feels, Wind,
// Rain, Radar, one 3D/Sat switch, Sound and Slope, each a 54 x 38 glass box with an SF Symbols-style icon, small caps
// label and value. Also the round Recenter button, the Radar sheet and the green slope card.
import { Sheet } from "./menus/ui";
import { RadarLoop } from "./menus/WeatherScreen";
import { slopeColor } from "../lib/greenSlope";
import { playTap } from "../lib/sounds";
import "./playstrip.css";

// Filled icons drawn after the SF Symbols the iPhone uses (24 x 24).
const GLYPHS = {
  // location.north.fill
  arrow: <path d="M12 2.5l7.2 18.2c.2.5-.3.9-.8.7L12 18.3l-6.4 3.1c-.5.2-1-.2-.8-.7z" fill="currentColor" />,
  // dot.radiowaves.left.and.right
  radar: <g fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
    <circle cx="12" cy="12" r="2" fill="currentColor" stroke="none" />
    <path d="M8.2 8.2a5.4 5.4 0 0 0 0 7.6M15.8 8.2a5.4 5.4 0 0 1 0 7.6M5.1 5.1a9.8 9.8 0 0 0 0 13.8M18.9 5.1a9.8 9.8 0 0 1 0 13.8" />
  </g>,
  // globe.americas.fill
  globe: <g>
    <circle cx="12" cy="12" r="9.5" fill="currentColor" />
    <path d="M7.4 5.6c1.5.2 2.4 1 2.2 2-.2.9-1.4 1-1.6 2-.2.9.9 1.5.8 2.6-.1 1-1.3 1.2-1.9 2-.5.6-.6 1.6-1.4 1.7A9.5 9.5 0 0 1 7.4 5.6zM13.2 3.6c.3.9-.4 1.6.2 2.4.7.9 2.1.3 2.8 1.2.6.8 0 2 .7 2.7.8.7 2.1.2 2.9.7a9.5 9.5 0 0 0-6.6-7zM12.5 13.5c1.3-.3 2.6.4 3 1.6.4 1.1-.4 1.8-.3 2.9.1.9.8 1.4.6 2.2a9.6 9.6 0 0 1-3.4 1.1c-.4-1.1.1-2.2-.4-3.2-.4-.9-1.6-1.2-1.6-2.2 0-1.2 1-2.1 2.1-2.4z" fill="rgba(0,0,0,0.38)" />
  </g>,
  // cube.fill
  cube: <g>
    <path d="M12 2.2l8.6 4.8L12 11.8 3.4 7z" fill="currentColor" />
    <path d="M3 8l8.4 4.7v9.2L3.6 17.5a1.2 1.2 0 0 1-.6-1z" fill="currentColor" opacity="0.8" />
    <path d="M21 8l-8.4 4.7v9.2l7.8-4.4a1.2 1.2 0 0 0 .6-1z" fill="currentColor" opacity="0.6" />
  </g>,
  // speaker.wave.2.fill
  sound: <g>
    <path d="M3 9.2h3.6L11.4 5c.6-.5 1.6-.1 1.6.7v12.6c0 .8-1 1.2-1.6.7l-4.8-4.2H3a1 1 0 0 1-1-1V10.2a1 1 0 0 1 1-1z" fill="currentColor" />
    <path d="M16 8.5a5 5 0 0 1 0 7M18.8 5.8a9 9 0 0 1 0 12.4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
  </g>,
  // speaker.slash.fill
  mute: <g>
    <path d="M3 9.2h3.6L11.4 5c.6-.5 1.6-.1 1.6.7v12.6c0 .8-1 1.2-1.6.7l-4.8-4.2H3a1 1 0 0 1-1-1V10.2a1 1 0 0 1 1-1z" fill="currentColor" />
    <path d="M2.5 3.5l18 17" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />
  </g>,
  // chart.line.downtrend.xyaxis
  slope: <g fill="none" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round">
    <path d="M3.5 3v17.5H21" /><path d="M6.5 7.5l4 4.5 3-2.5 5.5 6.5" />
  </g>,
  // scope
  scope: <g fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
    <circle cx="12" cy="12" r="7.5" /><circle cx="12" cy="12" r="1.6" fill="currentColor" stroke="none" />
    <path d="M12 1.8v4M12 18.2v4M1.8 12h4M18.2 12h4" />
  </g>,
  // chevron.left / chevron.right (heavy)
  left: <path d="M15 4.5L7.5 12l7.5 7.5" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />,
  right: <path d="M9 4.5l7.5 7.5L9 19.5" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />,
};

export function Glyph({ name, size = 15, color, style }) {
  return <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" style={{ display: "block", color, ...style }}>{GLYPHS[name]}</svg>;
}

function StripButton({ label, value, valueColor, icon, on, onClick, ariaLabel, ariaPressed, className = "" }) {
  return (
    <button type="button" className={`ps-btn${on ? " on" : ""} ${className}`} aria-label={ariaLabel} aria-pressed={ariaPressed}
      onClick={() => { playTap("mapbutton"); onClick(); }}>
      {icon}
      {label && <span className="ps-label">{label}</span>}
      {value != null && <span className="ps-value" style={valueColor && !on ? { color: valueColor } : undefined}>{value}</span>}
    </button>
  );
}

// Feels-like on the strip: below 70 blue, 70-79 normal, 80-89 orange, 90+ red with a slow flash and "Stay hydrated".
const tempColor = t => (t >= 90 ? "#ff524a" : t >= 80 ? "#ff9e33" : t < 70 ? "#60a5fa" : "#f0ead6");
function TempButton({ temp, onClick }) {
  const hot = temp >= 90;
  return (
    <button type="button" className={`ps-btn ps-temp${hot ? " hot" : ""}`} onClick={() => { playTap("click"); onClick(); }}
      aria-label={`Feels like ${temp} degrees${hot ? ". Very hot, stay hydrated" : ""}`} style={hot ? { borderColor: tempColor(temp) } : undefined}>
      <span className="ps-label" style={{ fontSize: 9 }}>Feels</span>
      <span className="ps-value ps-temp-v" style={{ color: tempColor(temp), fontSize: 17 }}>{temp}°</span>
      {hot && <span className="ps-hydrate">Stay hydrated</span>}
    </button>
  );
}

const rainText = m => (m == null ? "48h+" : m === 0 ? "Now" : m < 60 ? `${m}m` : `${Math.round(m / 60)}h`);
const rainColor = m => (m == null ? "#c8d8cc" : m === 0 ? "#f87171" : m < 60 ? "#fbbf24" : "#c8d8cc");

export default function PlayStrip({ style, onHelp, weather, wind, heading, onForecast, onRadar, is3D, onToggleMap, showMapToggle,
  soundOn, onToggleSound, slopeShown, onToggleSlope }) {
  return (
    <div className="ps-strip" style={style}>
      {onHelp && <StripButton label="Help" value="?" valueColor="#d4af37" onClick={onHelp} ariaLabel="How this app works" />}
      {weather?.feelsF != null && <TempButton temp={weather.feelsF} onClick={onForecast} />}
      {wind && (
        <StripButton value={wind.speed} onClick={onForecast} ariaLabel={`Wind ${wind.speed} miles per hour`}
          icon={<Glyph name="arrow" size={13} color="#60a5fa" style={{ transform: `rotate(${(wind.dir + 180 - (heading ?? 0)) % 360}deg)`, transition: "transform 0.25s ease-out" }} />} />
      )}
      {weather && <StripButton label="Rain" value={rainText(weather.rainMins)} valueColor={rainColor(weather.rainMins)} onClick={onForecast} ariaLabel="Rain. Show the forecast" />}
      <StripButton label="Radar" icon={<Glyph name="radar" size={15} color="#f0ead6" />} onClick={onRadar} ariaLabel="Show the rain radar" />
      {showMapToggle && (
        <StripButton label={is3D ? "Sat" : "3D"} icon={<Glyph name={is3D ? "globe" : "cube"} size={15} color="#f0ead6" />} onClick={onToggleMap}
          ariaLabel={is3D ? "Show the satellite map" : "Show the 3D hole"} />
      )}
      <StripButton label="Sound" icon={<Glyph name={soundOn ? "sound" : "mute"} size={14} color={soundOn ? "#f0ead6" : "#7a9e84"} />}
        onClick={onToggleSound} ariaLabel={soundOn ? "Sound on. Tap to turn off" : "Sound off. Tap to turn on"} />
      <StripButton label="Slope" on={slopeShown} icon={<Glyph name="slope" size={14} color={slopeShown ? "#0b1a10" : "#f0ead6"} />}
        onClick={onToggleSlope} ariaLabel={slopeShown ? "Hide green slope" : "Show approximate green slope"} ariaPressed={slopeShown} />
    </div>
  );
}

/** Satellite map only on the iPhone; here it frames the hole again in either view. */
export function RecenterButton({ style, onClick }) {
  return (
    <button type="button" className="ps-recenter" style={style} onClick={() => { playTap("mapbutton"); onClick(); }} aria-label="Recenter the hole">
      <Glyph name="scope" size={22} color="#d4af37" />
    </button>
  );
}

/** The iPhone's Radar sheet: the last hour of rain radar as a loop, plus the map overlay switch the website keeps. */
export function RadarSheet({ onClose, radarOnMap, onRadarOnMap }) {
  return (
    <Sheet title="Radar" onClose={onClose}>
      <RadarLoop />
      <button type="button" className={`mm-big${radarOnMap ? " mm-big-gold" : ""}`} onClick={() => { onRadarOnMap(!radarOnMap); onClose(); }}>
        <span>{radarOnMap ? "Hide radar on the hole map" : "Show radar on the hole map"}</span>
      </button>
    </Sheet>
  );
}

/** The slope card: the green seen from where you are (the far side of the green at the top), colours and arrows. */
export function GreenSlopeCard({ map, facing, onClose, style }) {
  const W = 260, H = 170;
  const s = Math.min(W, H) / 2 / (map.radius + 2), a = facing * Math.PI / 180;
  const pt = (x, y) => {
    const rx = x * Math.cos(a) - y * Math.sin(a), ry = x * Math.sin(a) + y * Math.cos(a);
    return [W / 2 + rx * s, H / 2 - ry * s];
  };
  const ring = map.outline.map(([x, y]) => pt(x, y).map(v => v.toFixed(1)).join(",")).join(" ");
  const clip = `slope-clip-${Math.round(map.center.lng * 1e6)}`;
  return (
    <div className="ps-slope" style={style} role="img" aria-label={`Approximate green slope. Steepest about ${Math.round(map.maxPercent)} percent.`}>
      <div className="ps-slope-head">
        <span>Approximate green slope</span>
        <button type="button" onClick={() => { playTap("click"); onClose(); }} aria-label="Close green slope">✕</button>
      </div>
      <svg viewBox={`0 0 ${W} ${H}`} width="100%" style={{ display: "block", maxHeight: 170 }}>
        <defs><clipPath id={clip}><polygon points={ring} /></clipPath></defs>
        <g clipPath={`url(#${clip})`}>
          {map.cells.map((c, i) => {
            const [x, y] = pt(c.x, c.y);
            return <rect key={i} x={x - s * 0.6} y={y - s * 0.6} width={s * 1.2} height={s * 1.2} fill={slopeColor(c.percent)} />;
          })}
        </g>
        <polygon points={ring} fill="none" stroke="rgba(255,255,255,0.8)" strokeWidth="1.5" />
        {map.arrows.filter(c => c.percent >= 0.5).map((c, i) => {
          const [x, y] = pt(c.x, c.y), dir = c.down - a, len = s * Math.min(2.6, 1.2 + c.percent * 0.35);
          const tx = x + Math.cos(dir) * len, ty = y - Math.sin(dir) * len, back = dir + Math.PI;
          const wing = d => `M${tx},${ty}L${tx + Math.cos(back + d) * len * 0.45},${ty - Math.sin(back + d) * len * 0.45}`;
          return <path key={i} d={`M${x},${y}L${tx},${ty}${wing(0.5)}${wing(-0.5)}`} stroke="rgba(0,0,0,0.75)" strokeWidth="1.4" strokeLinecap="round" fill="none" />;
        })}
      </svg>
      <div className="ps-slope-key">
        {[[0.5, "<1%"], [1.5, "1-2"], [2.5, "2-3"], [3.5, "3-4"], [5, "4%+"]].map(([v, t]) => (
          <span key={t}><i style={{ background: slopeColor(v) }} />{t}</span>
        ))}
      </div>
      <p className="ps-slope-note">Arrows pointing downhill are approximate.</p>
    </div>
  );
}
