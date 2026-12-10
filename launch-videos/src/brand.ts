import {loadFont} from '@remotion/fonts';
import {staticFile} from 'remotion';

// The app's look: clear glass over a deep green, FileCaddy's icon green as the accent.
export const brand = {
  font: 'Inter, -apple-system, system-ui, sans-serif',
  green: '#1f9d57',
  greenLight: '#43d483',
  greenDeep: '#0e7a3a',
  ink: '#ffffff',
  mute: 'rgba(255,255,255,.72)',
  glass: 'rgba(38,52,60,.5)',
  glassLine: 'rgba(255,255,255,.28)',
  version: '1.0.4',
  tools: 51,
  price: '$19',
  site: 'filecaddy.app',
};

export const screens = {
  home: 'screens/home-dark.webp',
  tools: 'screens/tools-dark.webp',
  files: 'screens/files-dark.webp',
  homeLight: 'screens/home-light.webp',
  toolsLight: 'screens/tools-light.webp',
  filesLight: 'screens/files-light.webp',
} as const;

export type ScreenName = keyof typeof screens;

loadFont({
  family: 'Inter',
  url: staticFile('fonts/inter-latin-wght-normal.woff2'),
  weight: '100 900',
});
