import React from 'react';

// Small illustrated tool icons in the app's style: a category-coloured rounded tile with a white line glyph.

export const cats = {
  video: ['#f58a6b', '#e0502f'],
  audio: ['#f7c24a', '#ec9a1c'],
  images: ['#62c3f5', '#2d7fe0'],
  pdf: ['#a184f8', '#6d44e4'],
  files: ['#4fd1b4', '#16a085'],
} as const;
export type Cat = keyof typeof cats;

const S = {fill: 'none', stroke: '#fff', strokeWidth: 1.9, strokeLinecap: 'round', strokeLinejoin: 'round'} as const;

export const glyphs: Record<string, React.ReactNode> = {
  play: (
    <>
      <rect x="3" y="5" width="18" height="14" rx="3" {...S} />
      <path d="M10 9.2v5.6l4.6-2.8z" fill="#fff" stroke="none" />
    </>
  ),
  scissors: (
    <>
      <circle cx="6.5" cy="7" r="2.6" {...S} />
      <circle cx="6.5" cy="17" r="2.6" {...S} />
      <path d="M8.6 8.6 20 18M8.6 15.4 20 6" {...S} />
    </>
  ),
  shrink: (
    <>
      <path d="M4 10h6V4M20 14h-6v6" {...S} />
      <path d="M10 10 4 4M14 14l6 6" {...S} />
    </>
  ),
  vertical: (
    <>
      <rect x="7.5" y="3" width="9" height="18" rx="2.5" {...S} />
      <path d="M11 9.5v5l4-2.5z" fill="#fff" stroke="none" />
    </>
  ),
  gif: (
    <>
      <rect x="3" y="6" width="18" height="12" rx="3" {...S} />
      <text x="12" y="15.2" textAnchor="middle" fontSize="7.2" fontWeight={800} fill="#fff" fontFamily="Inter, sans-serif">GIF</text>
    </>
  ),
  wave: <path d="M3 12h2M7 8v8M10 5v14M13 9v6M16 6.5v11M19 10v4M21 12h0" {...S} />,
  mic: (
    <>
      <rect x="9" y="3" width="6" height="11" rx="3" {...S} />
      <path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21" {...S} />
    </>
  ),
  transcript: (
    <>
      <path d="M4 6h16M4 10.5h12M4 15h16M4 19.5h9" {...S} />
    </>
  ),
  subtitles: (
    <>
      <rect x="3" y="5" width="18" height="14" rx="3" {...S} />
      <path d="M6.5 13.5h4M12.5 13.5h5M6.5 16.5h7" {...S} />
    </>
  ),
  photo: (
    <>
      <rect x="3" y="4.5" width="18" height="15" rx="3" {...S} />
      <circle cx="9" cy="9.5" r="1.8" fill="#fff" stroke="none" />
      <path d="m4 17 5-5 4 4 2.5-2.5L20 18" {...S} />
    </>
  ),
  crop: <path d="M7 3v14h14M3 7h14v14" {...S} />,
  wand: (
    <>
      <path d="m4 20 11-11M13 7l4 4" {...S} />
      <path d="M17.5 3.5v3M16 5h3M20 9v2M19 10h2M8.5 3.5v2M7.5 4.5h2" {...S} />
    </>
  ),
  resize: (
    <>
      <rect x="3" y="9" width="12" height="12" rx="2" {...S} />
      <path d="M13 3h8v8M21 3l-7 7" {...S} />
    </>
  ),
  rotate: (
    <>
      <path d="M20 12a8 8 0 1 1-2.4-5.7" {...S} />
      <path d="M20 4v4.5h-4.5" {...S} />
    </>
  ),
  doc: (
    <>
      <path d="M6 3h8l4 4v14H6z" {...S} />
      <path d="M14 3v4h4M9 12h6M9 15.5h6M9 19h3" {...S} />
    </>
  ),
  merge: (
    <>
      <rect x="3" y="3" width="10" height="13" rx="2" {...S} />
      <rect x="11" y="8" width="10" height="13" rx="2" {...S} />
    </>
  ),
  sign: (
    <>
      <path d="M3 18c3-6 5-6 5-2s2 3 4-1 3-3 3 0 2 2 6-2" {...S} />
      <path d="M3 21h18" {...S} />
    </>
  ),
  lock: (
    <>
      <rect x="5" y="10.5" width="14" height="10.5" rx="2.5" {...S} />
      <path d="M8 10.5V8a4 4 0 0 1 8 0v2.5" {...S} />
    </>
  ),
  pages: (
    <>
      <rect x="4" y="3" width="10" height="13" rx="1.8" {...S} />
      <rect x="10" y="8" width="10" height="13" rx="1.8" {...S} />
      <path d="M13 14.5h4M13 17.5h4" {...S} />
    </>
  ),
  ocr: (
    <>
      <path d="M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3" {...S} />
      <path d="M8 9.5h8M8 12.5h8M8 15.5h5" {...S} />
    </>
  ),
  folder: <path d="M3 7a2 2 0 0 1 2-2h4l2 2.5h8a2 2 0 0 1 2 2V18a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" {...S} />,
  tag: (
    <>
      <path d="M3 12.5V4h8.5L21 13.5 12.5 22z" {...S} />
      <circle cx="7.8" cy="8.8" r="1.4" fill="#fff" stroke="none" />
    </>
  ),
  calendar: (
    <>
      <rect x="3.5" y="5" width="17" height="15.5" rx="2.5" {...S} />
      <path d="M3.5 10h17M8 3v4M16 3v4M8 14h2M14 14h2M8 17h2" {...S} />
    </>
  ),
  zip: (
    <>
      <path d="M4 8 12 4l8 4v9l-8 4-8-4z" {...S} />
      <path d="m4 8 8 4 8-4M12 12v9" {...S} />
    </>
  ),
  download: (
    <>
      <path d="M12 3v12M7 10.5l5 5 5-5" {...S} />
      <path d="M4 17.5V20h16v-2.5" {...S} />
    </>
  ),
  globe: (
    <>
      <circle cx="12" cy="12" r="9" {...S} />
      <path d="M3 12h18M12 3c3 3.2 3 14.8 0 18M12 3c-3 3.2-3 14.8 0 18" {...S} />
    </>
  ),
  snip: (
    <>
      <rect x="3" y="5" width="18" height="14" rx="2.5" {...S} strokeDasharray="3 2.6" />
      <path d="M9 12h6M12 9v6" {...S} />
    </>
  ),
  checksum: (
    <>
      <path d="M12 3 4.5 6v5.5c0 4.5 3.2 8 7.5 9.5 4.3-1.5 7.5-5 7.5-9.5V6z" {...S} />
      <path d="m8.8 12 2.3 2.3 4.2-4.3" {...S} />
    </>
  ),
};

export const ToolIcon: React.FC<{cat: Cat; glyph: string; size?: number; style?: React.CSSProperties}> = ({cat, glyph, size = 64, style}) => {
  const [a, b] = cats[cat];
  return (
    <div
      style={{
        width: size,
        height: size,
        borderRadius: size * 0.27,
        background: `linear-gradient(180deg,${a},${b})`,
        display: 'grid',
        placeItems: 'center',
        boxShadow: `inset 0 1px 0 rgba(255,255,255,.4), 0 8px 18px ${b}40`,
        position: 'relative',
        overflow: 'hidden',
        ...style,
      }}
    >
      <div style={{position: 'absolute', inset: 0, background: 'linear-gradient(180deg,rgba(255,255,255,.22),rgba(255,255,255,0) 55%)'}} />
      <svg width={size * 0.56} height={size * 0.56} viewBox="0 0 24 24" style={{position: 'relative'}}>
        {glyphs[glyph]}
      </svg>
    </div>
  );
};

// The order tiles appear in the "101 tools" wall: a mix across categories so neighbours differ.
export const wall: {cat: Cat; glyph: string}[] = [
  {cat: 'video', glyph: 'shrink'},
  {cat: 'pdf', glyph: 'merge'},
  {cat: 'images', glyph: 'photo'},
  {cat: 'audio', glyph: 'wave'},
  {cat: 'files', glyph: 'folder'},
  {cat: 'video', glyph: 'scissors'},
  {cat: 'pdf', glyph: 'sign'},
  {cat: 'images', glyph: 'wand'},
  {cat: 'audio', glyph: 'transcript'},
  {cat: 'files', glyph: 'tag'},
  {cat: 'video', glyph: 'vertical'},
  {cat: 'pdf', glyph: 'lock'},
  {cat: 'images', glyph: 'crop'},
  {cat: 'audio', glyph: 'mic'},
  {cat: 'files', glyph: 'calendar'},
  {cat: 'video', glyph: 'gif'},
  {cat: 'pdf', glyph: 'ocr'},
  {cat: 'images', glyph: 'resize'},
  {cat: 'audio', glyph: 'subtitles'},
  {cat: 'files', glyph: 'zip'},
  {cat: 'video', glyph: 'play'},
  {cat: 'pdf', glyph: 'pages'},
  {cat: 'images', glyph: 'rotate'},
  {cat: 'video', glyph: 'download'},
  {cat: 'files', glyph: 'checksum'},
  {cat: 'pdf', glyph: 'doc'},
  {cat: 'images', glyph: 'snip'},
  {cat: 'files', glyph: 'globe'},
];
