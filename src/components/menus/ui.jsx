// Shared pieces for the menus that match the iPhone app: picture tiles, the big back bar, cards, toggles and the
// two-choice switch. Styles are in menus.css (class names start with "mm-").
import "./menus.css";

// Simple line icons standing in for the iPhone's SF Symbols.
const PATHS = {
  flag: "M5 21V4M5 4h11l-2 4 2 4H5",
  clipboard: "M9 4h6v3H9zM7 5H5v16h14V5h-2M8 12h8M8 16h5",
  weather: "M8 14a4 4 0 1 1 4-6M7 19h10a3 3 0 0 0 0-6 5 5 0 0 0-9.5 1.5A2.5 2.5 0 0 0 7 19zM8 2v2M2 8h2M3.8 3.8l1.4 1.4",
  menu: "M4 6h16M4 12h16M4 18h16",
  person: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c0-4 4-6 8-6s8 2 8 6",
  clock: "M3 12a9 9 0 1 0 3-6.7M3 4v4h4M12 7v5l3 2",
  people: "M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7zM2 20c0-3.5 3-5.5 7-5.5s7 2 7 5.5M16 4.5a3.5 3.5 0 0 1 0 6.5M18 14.8c2.4.6 4 2.3 4 5.2",
  qr: "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h2v2h-2zM18 18h2v2h-2zM14 18h2M18 14h2",
  scan: "M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4M4 12h16",
  chart: "M3 20h18M5 16l5-5 4 3 6-7",
  gear: "M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z",
  bars: "M4 20V10M10 20V4M16 20v-7M22 20H2",
  house: "M3 11l9-7 9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z",
  trophy: "M8 4h8v5a4 4 0 0 1-8 0zM8 6H4v1a4 4 0 0 0 4 4M16 6h4v1a4 4 0 0 1-4 4M12 13v4M8 21h8M9 17h6v4H9z",
  book: "M4 4h6a3 3 0 0 1 3 3v13a2 2 0 0 0-2-2H4zM20 4h-5a3 3 0 0 0-3 3v13a2 2 0 0 1 2-2h6z",
  access: "M12 5a1.5 1.5 0 1 0 0-3 1.5 1.5 0 0 0 0 3zM5 8l7 1.5L19 8M12 9.5V14l-3 7M12 14l3 7",
  info: "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM12 16v-5M12 8h.01",
  checkered: "M5 21V4h14v10H5M5 4h3.5v3.5H5zM12 4h3.5v3.5H12zM8.5 7.5H12V11H8.5zM15.5 7.5H19V11h-3.5zM5 11h3.5v3H5zM12 11h3.5v3H12z",
  back: "M15 5l-7 7 7 7",
  chevron: "M9 5l7 7-7 7",
  mail: "M3 6h18v12H3zM3 6l9 7 9-7",
  hand: "M8 13V5a1.5 1.5 0 0 1 3 0v6M11 11V3.5a1.5 1.5 0 0 1 3 0V11M14 11V5a1.5 1.5 0 0 1 3 0v8c0 4.5-3 8-7 8-3 0-4.5-2-6-5l-1.5-3a1.5 1.5 0 0 1 2.6-1.5L8 13",
  glossary: "M4 4h12a2 2 0 0 1 2 2v14H6a2 2 0 0 1-2-2zM4 18a2 2 0 0 1 2-2h12M8 8h6M8 11h4",
  sparkle: "M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8zM19 16l.8 2.2L22 19l-2.2.8L19 22l-.8-2.2L16 19l2.2-.8z",
  pencil: "M4 20h4L19 9l-4-4L4 16zM14 6l4 4",
  link: "M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1",
  message: "M4 5h16v11H8l-4 4z",
  map: "M9 4L3 6v14l6-2 6 2 6-2V4l-6 2zM9 4v14M15 6v14",
};

export function Icon({ name, size = 24, color = "currentColor", stroke = 2 }) {
  return (
    <svg className="mm-icon" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={stroke}
      strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d={PATHS[name] || PATHS.info} />
    </svg>
  );
}

const POS = { top: "50% 0%", bottom: "50% 100%", leading: "0% 50%", trailing: "100% 50%", center: "50% 50%",
  topLeading: "0% 0%", topTrailing: "100% 0%", bottomLeading: "0% 100%", bottomTrailing: "100% 100%" };

/** A big picture tile: a piece of the course photo, a tint, an icon, a title and a short line under it. */
export function Tile({ title, subtitle, icon, tint = "#d4af37", photo = "center", height = 128, onClick, wide }) {
  return (
    <button type="button" className={`mm-tile${wide ? " mm-tile-wide" : ""}`} onClick={onClick} style={{ height, backgroundPosition: POS[photo] || POS.center }}>
      <span className="mm-tile-tint" style={{ background: `linear-gradient(180deg, ${tint}59, rgba(0,0,0,0.78))` }} />
      <span className="mm-tile-body">
        <Icon name={icon} size={34} color={tint} stroke={2.2} />
        <span className="mm-tile-title">{title}</span>
        {subtitle && <span className="mm-tile-sub">{subtitle}</span>}
      </span>
    </button>
  );
}

export function TileGrid({ children }) {
  return <div className="mm-tile-grid">{children}</div>;
}

/** The big "‹ More" back bar used on every screen opened from a tile. */
export function BackBar({ title, back, onBack, right }) {
  return (
    <div className="mm-backbar">
      <button type="button" className="mm-back-btn" onClick={onBack}><Icon name="back" size={18} stroke={2.6} />{back}</button>
      <span className="mm-backbar-title">{title}</span>
      {right}
    </div>
  );
}

/** A full page with the grass background: optional back bar, then a scrolling body. */
export function Page({ title, back, onBack, right, children, pad = true }) {
  return (
    <div className="mm-page">
      {onBack && <BackBar title={title} back={back} onBack={onBack} right={right} />}
      <div className={`mm-page-body${pad ? " mm-pad" : ""}`}>{children}</div>
    </div>
  );
}

export function Card({ children, style, className = "" }) {
  return <div className={`mm-card ${className}`} style={style}>{children}</div>;
}

export function Toggle({ label, checked, onChange, note }) {
  return (
    <div className="mm-toggle-row">
      <label className="mm-toggle">
        <span className="mm-toggle-label">{label}</span>
        <input type="checkbox" role="switch" checked={!!checked} onChange={e => onChange(e.target.checked)} />
        <span className="mm-switch" aria-hidden="true" />
      </label>
      {note && <p className="mm-note">{note}</p>}
    </div>
  );
}

/** Two or three choices side by side (the iPhone's segmented control). */
export function Segmented({ value, options, onChange, label }) {
  return (
    <div className="mm-seg" role="radiogroup" aria-label={label}>
      {options.map(([v, l]) => (
        <button key={v} type="button" role="radio" aria-checked={value === v} className={value === v ? "on" : ""} onClick={() => onChange(v)}>{l}</button>
      ))}
    </div>
  );
}

/** A row in a list: icon, label, optional value, chevron. */
export function Row({ icon, label, value, onClick, danger, href }) {
  const inner = (
    <>
      {icon && <Icon name={icon} size={22} color={danger ? "#f87171" : "#d4af37"} />}
      <span className="mm-row-label" style={danger ? { color: "#f87171" } : undefined}>{label}</span>
      {value != null && <span className="mm-row-value">{value}</span>}
      <Icon name={href ? "link" : "chevron"} size={16} color="rgba(200,216,204,0.6)" />
    </>
  );
  return href
    ? <a className="mm-row" href={href} target="_blank" rel="noreferrer">{inner}</a>
    : <button type="button" className="mm-row" onClick={onClick}>{inner}</button>;
}

/** A sheet over the screen with a Done button (iPhone sheets). */
export function Sheet({ title, onClose, children }) {
  return (
    <div className="mm-sheet-wrap" role="dialog" aria-modal="true" aria-label={title} onClick={onClose}>
      <div className="mm-sheet" onClick={e => e.stopPropagation()}>
        <div className="mm-sheet-head">
          <span className="mm-sheet-title">{title}</span>
          <button type="button" className="mm-sheet-done" onClick={onClose}>Done</button>
        </div>
        <div className="mm-sheet-body">{children}</div>
      </div>
    </div>
  );
}

/** Large outlined action button (iPhone BigActionButton). */
export function BigButton({ icon, children, onClick, gold, disabled, type = "button" }) {
  return (
    <button type={type} className={`mm-big${gold ? " mm-big-gold" : ""}`} onClick={onClick} disabled={disabled}>
      {icon && <Icon name={icon} size={24} stroke={2.4} />}<span>{children}</span>
    </button>
  );
}
