// The iPhone app's bottom bar: Keep score (Scorecard during a round), Weather, a bigger round Play in the middle,
// More and Me.
import { Icon } from "./ui";

export default function TabBar({ active, scoring, onScore, onWeather, onPlay, onMore, onMe }) {
  const tab = (key, icon, label, action) => (
    <button key={key} type="button" className={`mm-tab${active === key ? " on" : ""}`} onClick={action} aria-current={active === key ? "page" : undefined}>
      <Icon name={icon} size={24} />
      <span>{label}</span>
    </button>
  );
  return (
    <nav className="mm-tabbar" aria-label="Main">
      {tab("score", "clipboard", scoring ? "Scorecard" : "Keep score", onScore)}
      {tab("weather", "weather", "Weather", onWeather)}
      <button type="button" className={`mm-tab mm-tab-play${active === "hole" ? " on" : ""}`} onClick={onPlay} aria-label="Play">
        <span className="mm-play-ring"><Icon name="flag" size={24} stroke={2.6} /></span>
        <span>Play</span>
      </button>
      {tab("more", "menu", "More", onMore)}
      {tab("profile", "person", "Me", onMe)}
    </nav>
  );
}
