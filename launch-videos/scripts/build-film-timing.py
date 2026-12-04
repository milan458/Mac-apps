"""Cut the ElevenLabs narration into one clip per scene and write src/film/timing.json.

Times are the word timings from an ElevenLabs Scribe transcript of voice-take-a.mp3.
Usage: python3 scripts/build-film-timing.py <voice.mp3> <music.mp3>
"""
import json, subprocess, sys, shutil, os

voice, music = sys.argv[1], sys.argv[2]
# (scene id, scene length s, voice starts at s, [(caption, start, end) in narration time])
plan = [
    ("hook", 5.5, 2.4, [("You know this feeling.", 0.26, 1.38)]),
    ("usual", 9, 0.5, [("So you find some converter site.", 2.6, 4.32),
                       ("You upload a private file to a stranger,", 4.84, 7.0),
                       ("or you pay for one more subscription.", 7.54, 9.86)]),
    ("reveal", 6, 0.3, [("Or you just drop it on FileCaddy.", 10.7, 12.96)]),
    ("fit", 14, 0.4, [("Tell it where the file is going:", 13.94, 15.24),
                      ("Discord, WhatsApp, email.", 15.6, 17.42),
                      ("FileCaddy makes it fit,", 17.94, 19.24),
                      ("and it still looks the same.", 19.64, 21.06)]),
    ("tools", 16, 0.3, [("And it's not only size.", 21.86, 23.16),
                        ("Open iPhone photos anywhere.", 23.6, 25.3),
                        ("Sign a contract.", 25.8, 26.62),
                        ("Turn a meeting into text.", 27.04, 28.46),
                        ("Cut out a product photo.", 28.92, 30.08),
                        ("Fifty-one tools in one app.", 30.64, 32.52),
                        ("Drop a file, and it picks the right one.", 32.98, 34.86)]),
    ("private", 12, 0.5, [("All of it runs on your Mac.", 35.8, 37.1),
                          ("Nothing is uploaded.", 37.64, 38.58),
                          ("Not your contracts, not your photos, not your meetings.", 39.04, 42.02),
                          ("Your originals stay right where they were.", 42.44, 44.34)]),
    ("ai", 5, 0.3, [("It even works inside AI apps like Claude.", 45.08, 47.54)]),
    ("pay", 10, 0.5, [("FileCaddy.", 48.36, 48.96),
                      ("Pay once, nineteen dollars, and it's yours.", 49.4, 51.92),
                      ("Make every file fit.", 52.34, 53.74)]),
]
out = "public/audio"
os.makedirs(out, exist_ok=True)
shutil.copy(music, f"{out}/music.mp3")
scenes = []
for i, (sid, dur, at, lines) in enumerate(plan):
    a = max(0, lines[0][1] - 0.12)
    b = lines[-1][2] + 0.25
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-ss", f"{a:.3f}", "-to", f"{b:.3f}", "-i", voice,
                    "-af", "afade=t=in:d=0.04,areverse,afade=t=in:d=0.08,areverse", f"{out}/vo-{i + 1}.mp3"], check=True)
    scenes.append({"id": sid, "duration": dur, "voiceAt": at, "voiceLength": round(b - a, 2),
                   "lines": [{"text": t, "start": round(s - a, 2), "end": round(e - a, 2)} for t, s, e in lines]})
    assert at + (b - a) <= dur, sid
json.dump({"music": "audio/music.mp3", "scenes": scenes}, open("src/film/timing.json", "w"), indent=1)
print("total", sum(s["duration"] for s in scenes), "s")
