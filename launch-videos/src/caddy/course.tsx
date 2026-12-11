import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {clamp, easeInOut, glass, green, ink} from './kit';

// A top-down golf course in thin lines, laid on a tilted plane. The camera rides a golf ball along a dotted
// path between flags, the way the reference flies over its race track between chapters.

const W = 2400;
const H = 1600;
// Loop of control points; flags sit on some of them.
const ctrl: [number, number][] = [
  [520, 1180], // 0 tee: Hole 1
  [820, 760],
  [1240, 520],
  [1720, 460], // 3 Results
  [1980, 760],
  [1800, 1160],
  [1300, 1300],
  [860, 1340],
];
export const flags: Record<string, number> = {tee: 0, results: 3};

// Closed Catmull-Rom spline sampled into a dense polyline.
const sample = (() => {
  const pts: [number, number][] = [];
  const n = ctrl.length;
  for (let i = 0; i < n; i++) {
    const p0 = ctrl[(i - 1 + n) % n];
    const p1 = ctrl[i];
    const p2 = ctrl[(i + 1) % n];
    const p3 = ctrl[(i + 2) % n];
    for (let s = 0; s < 40; s++) {
      const t = s / 40;
      const t2 = t * t;
      const t3 = t2 * t;
      const f = (a: number, b: number, c: number, d: number) => 0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3);
      pts.push([f(p0[0], p1[0], p2[0], p3[0]), f(p0[1], p1[1], p2[1], p3[1])]);
    }
  }
  return pts;
})();
const at = (u: number): [number, number] => {
  const L = sample.length;
  const x = (((u % 1) + 1) % 1) * L;
  const i = Math.floor(x);
  const f = x - i;
  const a = sample[i % L];
  const b = sample[(i + 1) % L];
  return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f];
};
const uOf = (ctrlIndex: number) => ctrlIndex / ctrl.length;
const toPath = (from: number, to: number) => {
  const steps = Math.max(2, Math.ceil(Math.abs(to - from) * sample.length));
  let d = '';
  for (let s = 0; s <= steps; s++) {
    const [x, y] = at(from + ((to - from) * s) / steps);
    d += `${s ? 'L' : 'M'}${x.toFixed(1)} ${y.toFixed(1)} `;
  }
  return d;
};

const Flag: React.FC<{x: number; y: number; label: string; on: boolean; wave: number}> = ({x, y, label, on, wave}) => (
  <g transform={`translate(${x} ${y})`}>
    <ellipse cx="0" cy="0" rx="90" ry="70" fill="rgba(67,212,131,.22)" />
    <circle cx="0" cy="0" r="10" fill="#fff" stroke="#c9d8cf" strokeWidth="2" />
    <line x1="0" y1="0" x2="0" y2="-120" stroke="#5c645f" strokeWidth="4" />
    <path d={`M0 -120 q 30 ${-8 + wave * 6} 62 ${6 + wave * 4} q -30 ${10 - wave * 4} -62 ${22}`} fill={on ? green : '#d65a4a'} />
    <foreignObject x="-160" y="-210" width="320" height="70">
      <div style={{display: 'flex', justifyContent: 'center'}}>
        <div style={{...glass, borderRadius: 999, padding: '10px 22px', fontSize: 30, fontWeight: 700, color: ink, display: 'flex', alignItems: 'center', gap: 12, whiteSpace: 'nowrap'}}>
          <span style={{width: 13, height: 13, borderRadius: 7, background: on ? green : '#c9c4b8'}} />
          {label}
        </div>
      </div>
    </foreignObject>
  </g>
);

// from/to: positions along the loop in "control point" units (0 = tee, 3 = Results, 8 = tee again).
export const Course: React.FC<{dur: number; from: number; to: number; labels: Record<number, string>; active?: number; hold?: number}> = ({dur, from, to, labels, active, hold = 0}) => {
  const frame = useCurrentFrame();
  const move = easeInOut(interpolate(frame, [0, dur - hold], [0, 1], clamp));
  const u0 = uOf(from);
  const u1 = uOf(to);
  const u = u0 + (u1 - u0) * move;
  const [bx, by] = at(u);
  // Camera: zoomed in on the ball at both ends, pulling out mid-flight.
  const zoomOut = Math.sin(move * Math.PI);
  const scale = interpolate(zoomOut, [0, 1], [1.05, 0.62]);
  const tilt = interpolate(zoomOut, [0, 1], [52, 40]);
  const turn = interpolate(move, [0, 1], [-8, 8]);
  const wave = Math.sin(frame / 5);
  return (
    <AbsoluteFill style={{perspective: 1600, perspectiveOrigin: '50% 40%'}}>
      <div
        style={{
          position: 'absolute',
          left: 960 - bx,
          top: 600 - by,
          width: W,
          height: H,
          transformOrigin: `${bx}px ${by}px`,
          transform: `rotateX(${tilt}deg) rotateZ(${turn}deg) scale(${scale})`,
        }}
      >
        <svg width={W} height={H} viewBox={`0 0 ${W} ${H}`} style={{overflow: 'visible'}}>
          {/* fairway and greens, drawn as soft shapes with thin outlines */}
          <path d={toPath(0, 1)} fill="none" stroke="rgba(67,212,131,.16)" strokeWidth="230" strokeLinecap="round" strokeLinejoin="round" />
          <path d={toPath(0, 1)} fill="none" stroke="rgba(31,157,87,.18)" strokeWidth="2" strokeDasharray="2 14" />
          <ellipse cx="1500" cy="1000" rx="170" ry="90" fill="rgba(230,214,170,.45)" stroke="rgba(190,170,120,.4)" strokeWidth="2" />
          <ellipse cx="1060" cy="980" rx="210" ry="120" fill="rgba(140,200,235,.32)" stroke="rgba(100,160,210,.35)" strokeWidth="2" />
          <ellipse cx="640" cy="560" rx="120" ry="70" fill="rgba(230,214,170,.4)" stroke="rgba(190,170,120,.35)" strokeWidth="2" />
          {/* the path travelled so far glows green */}
          <path d={toPath(u0, u)} fill="none" stroke={green} strokeWidth="9" strokeLinecap="round" strokeDasharray="1 20" />
          <path d={toPath(u0, u)} fill="none" stroke="rgba(67,212,131,.35)" strokeWidth="26" strokeLinecap="round" />
          {Object.entries(labels).map(([k, label]) => {
            const [x, y] = ctrl[Number(k) % ctrl.length];
            return <Flag key={k} x={x} y={y} label={label} on={active === Number(k)} wave={wave} />;
          })}
          {/* the ball */}
          <circle cx={bx} cy={by} r="18" fill="#fff" stroke="#cfd5d1" strokeWidth="2" />
          <circle cx={bx} cy={by} r="34" fill="none" stroke="rgba(31,157,87,.35)" strokeWidth="3" />
        </svg>
      </div>
    </AbsoluteFill>
  );
};
