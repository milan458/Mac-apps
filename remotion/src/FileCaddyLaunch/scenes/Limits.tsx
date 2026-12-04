import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { Backdrop } from "../../FileCaddyPromo/ui";
import { C, font } from "../../FileCaddyPromo/theme";
import { clamp, Say, usePop, When } from "../kit";
import { wf } from "../timeline";

const S = "limits" as const;

const Bang: React.FC<{ size?: number }> = ({ size = 56 }) => (
  <div
    style={{
      width: size,
      height: size,
      flex: "none",
      borderRadius: size / 2,
      background: C.red,
      color: "#fff",
      fontWeight: 900,
      fontSize: size * 0.62,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
    }}
  >
    !
  </div>
);

const Alert: React.FC<{
  at: number;
  app: string;
  title: string;
  msg: string;
  x: number;
  y: number;
  r: number;
  big?: boolean;
}> = ({ at, app, title, msg, x, y, r, big }) => {
  const frame = useCurrentFrame();
  const p = usePop(at, 12, 190);
  if (frame < at) return null;
  const k = big ? 1.35 : 1;
  return (
    <div
      style={{
        position: "absolute",
        left: x,
        top: y,
        width: 560 * k,
        padding: `${22 * k}px ${26 * k}px`,
        display: "flex",
        gap: 20 * k,
        alignItems: "center",
        borderRadius: 22 * k,
        background: "rgba(32,32,37,0.98)",
        border: `1px solid ${C.line}`,
        boxShadow: "0 30px 80px -20px rgba(0,0,0,0.9)",
        transform: `scale(${0.6 + 0.4 * p}) rotate(${r}deg)`,
        opacity: Math.min(1, p * 2),
        fontFamily: font,
      }}
    >
      <Bang size={52 * k} />
      <div>
        <div
          style={{
            fontSize: 19 * k,
            fontWeight: 600,
            color: C.soft,
            letterSpacing: "0.02em",
          }}
        >
          {app}
        </div>
        <div
          style={{
            fontSize: 30 * k,
            fontWeight: 750,
            color: C.ink,
            marginTop: 2,
          }}
        >
          {title}
        </div>
        <div style={{ fontSize: 23 * k, color: "#c9c9d1", marginTop: 2 }}>
          {msg}
        </div>
      </div>
    </div>
  );
};

// Limits match the app's own presets where it has them.
const WALL = [
  {
    app: "Discord",
    title: "File too large",
    msg: "Uploads are limited to 20 MB.",
    lim: "20 MB",
    x: 120,
    y: 110,
    r: -3,
  },
  {
    app: "Email",
    title: "Attachment too big",
    msg: "The limit is 25 MB.",
    lim: "25 MB",
    x: 1210,
    y: 80,
    r: 2,
  },
  {
    app: "Job application",
    title: "Upload failed",
    msg: "Your CV must be under 2 MB.",
    lim: "2 MB",
    x: 660,
    y: 270,
    r: 1,
  },
  {
    app: "WhatsApp",
    title: "Video too large",
    msg: "Videos can be up to 16 MB.",
    lim: "16 MB",
    x: 80,
    y: 500,
    r: 2,
  },
  {
    app: "Claude",
    title: "File too large",
    msg: "PDFs must be under 30 MB.",
    lim: "30 MB",
    x: 1260,
    y: 430,
    r: -2,
  },
  {
    app: "Visa form",
    title: "File rejected",
    msg: "Photos must be under 1 MB.",
    lim: "1 MB",
    x: 690,
    y: 640,
    r: -1,
  },
  {
    app: "School portal",
    title: "Upload failed",
    msg: "Maximum file size is 5 MB.",
    lim: "5 MB",
    x: 160,
    y: 860,
    r: -2,
  },
  {
    app: "Website form",
    title: "Too large",
    msg: "Please upload a file under 10 MB.",
    lim: "10 MB",
    x: 1200,
    y: 820,
    r: 3,
  },
];

/** The proud little limit badge each app wears. */
const Badge: React.FC<{
  at: number;
  lim: string;
  x: number;
  y: number;
  i: number;
}> = ({ at, lim, x, y, i }) => {
  const frame = useCurrentFrame();
  const p = usePop(at + i * 3, 9, 220);
  if (frame < at + i * 3) return null;
  const bob = Math.sin((frame - at) / 5 + i) * 4;
  return (
    <div
      style={{
        position: "absolute",
        left: x + 400,
        top: y - 34 + bob,
        transform: `scale(${p}) rotate(${8 - i * 2}deg)`,
        padding: "8px 18px",
        borderRadius: 999,
        background: "linear-gradient(180deg,#ffd76a,#e9a91c)",
        color: "#3a2500",
        fontFamily: font,
        fontWeight: 800,
        fontSize: 26,
        boxShadow: "0 10px 30px -8px rgba(233,169,28,0.6)",
        whiteSpace: "nowrap",
      }}
    >
      ★ MAX {lim}
    </div>
  );
};

const Browser: React.FC = () => {
  const frame = useCurrentFrame();
  const start = wf(S, "vo02", "So");
  const p = usePop(start, 18, 160);
  const midnight = wf(S, "vo02", "midnight");
  const hope = wf(S, "vo02", "hope");
  const prog = interpolate(frame, [start + 20, hope - 10], [0, 99], clamp);
  const blink = Math.floor(frame / 8) % 2 === 0;
  const clockPulse = usePop(midnight, 8, 220);
  return (
    <AbsoluteFill
      style={{
        alignItems: "center",
        justifyContent: "center",
        opacity: p,
        transform: `scale(${0.92 + 0.08 * p})`,
      }}
    >
      <div
        style={{
          width: 1380,
          height: 800,
          borderRadius: 20,
          overflow: "hidden",
          background: "#fffdf2",
          boxShadow: "0 50px 140px -30px rgba(0,0,0,0.95)",
          fontFamily: font,
          position: "relative",
        }}
      >
        <div
          style={{
            height: 66,
            background: "#e9e9ee",
            display: "flex",
            alignItems: "center",
            gap: 14,
            padding: "0 22px",
          }}
        >
          {["#ff5f57", "#febc2e", "#28c840"].map((c) => (
            <div
              key={c}
              style={{ width: 16, height: 16, borderRadius: 8, background: c }}
            />
          ))}
          <div
            style={{
              marginLeft: 18,
              flex: 1,
              height: 40,
              borderRadius: 10,
              background: "#fff",
              display: "flex",
              alignItems: "center",
              padding: "0 18px",
              fontSize: 22,
              color: "#555",
            }}
          >
            <span
              style={{ color: "#c0392b", fontWeight: 700, marginRight: 10 }}
            >
              Not secure
            </span>
            totally-free-pdf.example/compress?free=yes&amp;really=yes
          </div>
          <div
            style={{
              fontSize: 24,
              fontWeight: 700,
              color: "#333",
              transform: `scale(${1 + 0.25 * clockPulse * (frame < midnight + 30 ? 1 : 0)})`,
            }}
          >
            12:47 AM
          </div>
        </div>
        <div style={{ padding: "34px 48px", display: "flex", gap: 36 }}>
          <div style={{ flex: 1 }}>
            <div
              style={{
                fontSize: 64,
                fontWeight: 900,
                color: "#e3007a",
                letterSpacing: "-0.02em",
                lineHeight: 1,
              }}
            >
              FREE PDF COMPRESSOR!!!
            </div>
            <div
              style={{
                fontSize: 30,
                fontWeight: 700,
                color: "#1d4ed8",
                marginTop: 12,
              }}
            >
              100% safe. No signup.<sup>*</sup>
            </div>
            <div
              style={{
                marginTop: 34,
                padding: 28,
                borderRadius: 16,
                border: "4px dashed #f59e0b",
                background: "#fff7d6",
              }}
            >
              <div style={{ display: "flex", alignItems: "center", gap: 18 }}>
                <div
                  style={{
                    width: 64,
                    height: 80,
                    borderRadius: 8,
                    background: "#ef4444",
                    color: "#fff",
                    fontWeight: 800,
                    fontSize: 20,
                    display: "flex",
                    alignItems: "flex-end",
                    justifyContent: "center",
                    paddingBottom: 8,
                  }}
                >
                  PDF
                </div>
                <div>
                  <div style={{ fontSize: 32, fontWeight: 800, color: "#111" }}>
                    tax-return-2025.pdf
                  </div>
                  <div style={{ fontSize: 24, color: "#666" }}>
                    Uploading to our servers…
                  </div>
                </div>
              </div>
              <div
                style={{
                  marginTop: 22,
                  height: 28,
                  borderRadius: 14,
                  background: "#e5e7eb",
                  overflow: "hidden",
                }}
              >
                <div
                  style={{
                    width: `${prog}%`,
                    height: "100%",
                    background:
                      "repeating-linear-gradient(45deg,#22c55e 0 18px,#16a34a 18px 36px)",
                  }}
                />
              </div>
              <div
                style={{
                  marginTop: 10,
                  fontSize: 26,
                  fontWeight: 700,
                  color: "#111",
                }}
              >
                {Math.round(prog)}%
              </div>
            </div>
          </div>
          <div
            style={{
              width: 330,
              display: "flex",
              flexDirection: "column",
              gap: 20,
            }}
          >
            <div
              style={{
                height: 220,
                borderRadius: 12,
                background: blink ? "#fde047" : "#f97316",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                textAlign: "center",
                fontSize: 36,
                fontWeight: 900,
                color: "#7c2d12",
                padding: 20,
              }}
            >
              YOU ARE VISITOR #1,000,000!
            </div>
            <div
              style={{
                height: 220,
                borderRadius: 12,
                background: "#dbeafe",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                textAlign: "center",
                fontSize: 30,
                fontWeight: 800,
                color: "#1e3a8a",
                padding: 20,
              }}
            >
              Download our toolbar for faster PDFs
            </div>
          </div>
        </div>
        <When from={hope}>
          <div
            style={{
              position: "absolute",
              left: 48,
              bottom: 26,
              fontSize: 21,
              color: "#888",
            }}
          >
            * Your files may be stored, shared, or used for “improving our
            services”.
          </div>
        </When>
      </div>
    </AbsoluteFill>
  );
};

export const Limits: React.FC = () => {
  const frame = useCurrentFrame();
  const a1 = wf(S, "vo01", "File");
  const a2 = wf(S, "vo01", "Attachment");
  const a3 = wf(S, "vo01", "Upload");
  const every = wf(S, "vo02", "Every");
  const proud = wf(S, "vo02", "proud");
  const so = wf(S, "vo02", "So");
  const hope = wf(S, "vo02", "hope");
  const end = 567;

  // The three opening errors shake when the next one lands.
  const shake = (at: number) =>
    frame >= at && frame < at + 10
      ? Math.sin(frame * 3) * (10 - (frame - at))
      : 0;
  const out1 = interpolate(frame, [every - 6, every + 4], [1, 0], clamp);
  const dim = interpolate(frame, [proud - 6, proud + 4], [0, 0.55], clamp);
  const fadeOut = interpolate(frame, [end - 14, end], [1, 0], clamp);

  return (
    <Backdrop>
      <AbsoluteFill style={{ opacity: fadeOut }}>
        {frame < so ? (
          <>
            <AbsoluteFill
              style={{
                opacity: out1,
                transform: `translateX(${shake(a2) + shake(a3)}px)`,
              }}
            >
              <Alert
                at={a1}
                big
                app="Discord"
                title="File too large"
                msg="This video is 33.8 MB. The limit is 20 MB."
                x={300}
                y={200}
                r={-3}
              />
              <Alert
                at={a2}
                big
                app="Email"
                title="Attachment too big"
                msg="Attachments can be up to 25 MB."
                x={680}
                y={410}
                r={2}
              />
              <Alert
                at={a3}
                big
                app="Job application"
                title="Upload failed"
                msg="Your CV must be under 2 MB."
                x={420}
                y={620}
                r={-1}
              />
            </AbsoluteFill>
            <When from={every}>
              {WALL.map((w, i) => (
                <Alert key={w.app} at={every + i * 3} {...w} />
              ))}
              <AbsoluteFill
                style={{ backgroundColor: `rgba(10,10,12,${dim})` }}
              />
              {WALL.map((w, i) => (
                <Badge
                  key={w.app}
                  at={proud}
                  lim={w.lim}
                  x={w.x}
                  y={w.y}
                  i={i}
                />
              ))}
              <AbsoluteFill
                style={{ alignItems: "center", justifyContent: "center" }}
              >
                <div
                  style={{
                    padding: "26px 50px",
                    borderRadius: 28,
                    background: "rgba(10,10,12,0.88)",
                    opacity: interpolate(
                      frame,
                      [every + 24, every + 32],
                      [0, 1],
                      clamp,
                    ),
                  }}
                >
                  <Say at={every + 24} size={96}>
                    Every app has a size limit.
                  </Say>
                  <Say
                    at={proud}
                    size={54}
                    color="#ffd76a"
                    weight={650}
                    style={{ textAlign: "center", marginTop: 14 }}
                  >
                    And it’s very proud of it.
                  </Say>
                </div>
              </AbsoluteFill>
            </When>
          </>
        ) : (
          <>
            <Browser />
            <When from={hope}>
              <AbsoluteFill
                style={{
                  justifyContent: "flex-end",
                  alignItems: "center",
                  paddingBottom: 46,
                }}
              >
                <div
                  style={{
                    padding: "16px 40px",
                    borderRadius: 20,
                    background: "rgba(10,10,12,0.9)",
                  }}
                >
                  <Say at={hope} size={64}>
                    …and hope for the best.
                  </Say>
                </div>
              </AbsoluteFill>
            </When>
          </>
        )}
      </AbsoluteFill>
    </Backdrop>
  );
};
