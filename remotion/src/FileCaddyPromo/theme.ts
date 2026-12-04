import { loadFont } from "@remotion/fonts";
import { staticFile } from "remotion";

// Inter, the same font as filecaddy.app (SIL OFL, public/fonts/Inter-OFL.txt).
export const font = "Inter, system-ui, sans-serif";
export const fontLoaded = loadFont({
  family: "Inter",
  url: staticFile("fonts/inter-latin-wght-normal.woff2"),
  weight: "100 900",
});

// Matches the app's dark UI and the site's green.
export const C = {
  bg: "#0a0a0c",
  ink: "#f5f5f7",
  soft: "#a1a1aa",
  line: "rgba(255,255,255,0.12)",
  glass: "rgba(255,255,255,0.07)",
  green: "#3ccf7a",
  greenDeep: "#15803d",
  red: "#ff5a52",
  video: "#e8532a",
  videoTop: "#ff8a5b",
};

export const FPS = 30;
