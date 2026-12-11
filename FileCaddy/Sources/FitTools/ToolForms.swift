import FitCore
import Foundation

/// The options form of every tool: which option keys appear, how they're edited, and in what
/// words. Keys and values match each tool's `Options` struct in FitTools exactly
/// (ToolFormsTests checks this against the real defaults and decoders).
public enum ToolForms {
    public static func fields(for toolID: String) -> [OptionField] {
        switch toolID {
        // MARK: Video
        case "compress-video":
            return [
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.video),
                            help: "Each video comes out under this size. Long videos get a lower resolution to stay sharp."),
                OptionField("quality", "Strength", .choice(qualityLevels),
                            visibleWhen: nil),
                OptionField("stripMetadata", "Remove location and other metadata", .toggle),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
                OptionField("container", "File type", .choice(videoContainers), advanced: true),
                OptionField("maxShortSide", "Maximum height", .integer(range: 144...4320, unit: "px", optional: true),
                            help: "Shorter side of the frame, e.g. 1080 for 1080p. Empty keeps the original.", advanced: true),
                OptionField("maxFrameRate", "Maximum frame rate", .integer(range: 1...120, unit: "fps", optional: true),
                            help: "Empty keeps the original frame rate.", advanced: true),
            ]
        case "convert-video":
            return [
                OptionField("mode", "Convert", .choice([
                    .init("fast", "Fast (no re-encode)"),
                    .init("compatible", "Plays everywhere (H.264)"),
                    .init("hevc", "Smaller (HEVC)"),
                ]), help: "Fast only changes the container and keeps the quality exactly; it falls back to re-encoding when it has to."),
                OptionField("container", "File type", .choice(videoContainers)),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("stripMetadata", "Remove location and other metadata", .toggle, advanced: true),
            ]
        case "trim":
            return [
                OptionField("start", "Start at", .text(placeholder: "e.g. 0:05 (empty = beginning)", optional: false)),
                OptionField("end", "End at", .text(placeholder: "e.g. 1:30 (empty = end)", optional: false)),
                OptionField("trimStart", "Or cut from the start", .integer(range: 0...3600, unit: "seconds", optional: false),
                            help: "Handy for batches: removes the same amount from every file."),
                OptionField("trimEnd", "Or cut from the end", .integer(range: 0...3600, unit: "seconds", optional: false)),
                OptionField("precise", "Frame-exact cut (re-encodes, slower)", .toggle,
                            help: "Off: lossless, cuts at the nearest keyframe.", advanced: true),
            ]
        case "download-video":
            return [
                OptionField("quality", "Quality", .choice([
                    .init("best", "Best"),
                    .init("1080p", "1080p"),
                    .init("720p", "720p"),
                    .init("audio", "Audio only"),
                ]), help: "Paste links from YouTube, X, TikTok, Instagram, Vimeo and many other sites. The original file lands in your Downloads folder. Only download videos you have the right to save."),
                OptionField("start", "Only part of the video: from", .text(placeholder: "e.g. 1:05 (empty = beginning)", optional: false)),
                OptionField("end", "To", .text(placeholder: "e.g. 2:30 (empty = end)", optional: false)),
                OptionField("playlist", "Whole playlist", .toggle,
                            help: "For a playlist link, saves its videos (up to 50) instead of just the first.", advanced: true),
            ]
        case "resize-crop-video":
            return [
                OptionField("aspect", "Shape", .choice([
                    .init("original", "Original"),
                    .init("9:16", "Vertical 9:16"),
                    .init("1:1", "Square 1:1"),
                    .init("16:9", "Widescreen 16:9"),
                    .init("4:5", "Portrait 4:5"),
                    .init("free", "Free"),
                ]), help: "Drag the box on the preview to choose what's kept. Free lets you draw any rectangle."),
                OptionField("fill", "Frame", .choice([
                    .init("crop", "Fill (crop the edges)"),
                    .init("blur", "Whole picture, blurred background"),
                    .init("bars", "Whole picture, black bars"),
                ]), help: "Fill crops to the new shape. Whole picture keeps everything, so a landscape video becomes vertical without losing its sides.",
                            visibleWhen: .init("aspect", in: ["9:16", "1:1", "16:9", "4:5"])),
                OptionField("zoom", "Crop size", .slider(range: 0.2...1, step: 0.01, lowLabel: "Tighter", highLabel: "Largest"),
                            help: "Smaller keeps less of the picture, like zooming in.",
                            visibleWhen: .init("aspect", in: ["original", "9:16", "1:1", "16:9", "4:5"])),
                OptionField("focusX", "Left to right", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right"),
                            advanced: true, visibleWhen: .init("aspect", in: ["original", "9:16", "1:1", "16:9", "4:5"])),
                OptionField("focusY", "Top to bottom", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom"),
                            advanced: true, visibleWhen: .init("aspect", in: ["original", "9:16", "1:1", "16:9", "4:5"])),
                OptionField("maxShortSide", "Size", .integer(range: 144...4320, unit: "px", optional: true),
                            help: "Shorter side of the result: 1080, 720 or 480. Empty keeps the cropped size. Never made bigger."),
                OptionField("removeAudio", "Remove audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
                OptionField("container", "File type", .choice(videoContainers), advanced: true),
            ]
        case "make-clips":
            return [
                OptionField("clips", "Clips", .text(placeholder: "e.g. 0:12-0:45, 1:30-2:10", optional: false),
                            help: "Mark them on the timeline, or type start-end times separated by commas. Each becomes its own video."),
                OptionField("chunkSeconds", "With no clips marked, cut it all into clips of",
                            .integer(range: 0...3600, unit: "seconds (0 = just the first minute)", optional: false)),
                OptionField("aspect", "Shape", .choice([
                    .init("9:16", "Vertical 9:16"),
                    .init("1:1", "Square 1:1"),
                    .init("4:5", "Portrait 4:5"),
                    .init("original", "Original"),
                ]), help: "9:16 is for TikTok, Reels and Shorts; 1:1 and 4:5 for feed posts."),
                OptionField("fill", "Frame", .choice([
                    .init("crop", "Fill (crop the sides)"),
                    .init("blur", "Whole picture, blurred background"),
                    .init("bars", "Whole picture, black bars"),
                ]), visibleWhen: .init("aspect", in: ["9:16", "1:1", "4:5"])),
                OptionField("reframe", "Keep in view", .choice([
                    .init("faces", "Follow faces"),
                    .init("center", "The middle"),
                ]), help: "Follow faces pans smoothly to keep the speaker in the frame.",
                            visibleWhen: .init("fill", in: ["crop"])),
                OptionField("captions", "Captions", .choice([
                    .init("burnedIn", "Burned in"),
                    .init("off", "Off"),
                ]), help: "Made on this Mac from the speech (nothing is uploaded), or from a .srt with the same name next to the video."),
                OptionField("captionStyle", "Caption style", .choice([
                    .init("highlight", "Highlight the spoken word"),
                    .init("plain", "All white"),
                ]), visibleWhen: .init("captions", in: ["burnedIn"])),
                OptionField("platform", "Posting to", .choice([
                    .init("any", "Anywhere"),
                    .init("tiktok", "TikTok"),
                    .init("reels", "Instagram Reels"),
                    .init("shorts", "YouTube Shorts"),
                ]), help: "Warns when a clip is longer than the platform allows."),
                OptionField("language", "Speech language", .text(placeholder: "This Mac's language, or e.g. en-US, fr-FR", optional: false),
                            help: "Add speech languages in System Settings › Keyboard › Dictation.", advanced: true,
                            visibleWhen: .init("captions", in: ["burnedIn"])),
                OptionField("useSubtitleFile", "Use a matching .srt or .vtt next to the video", .toggle, advanced: true,
                            visibleWhen: .init("captions", in: ["burnedIn"])),
                OptionField("size", "Size", .integer(range: 240...2160, unit: "px (shorter side)", optional: false),
                            help: "1080 makes 1080×1920 clips, what TikTok, Reels and Shorts expect.", advanced: true),
                OptionField("maxFrameRate", "Maximum frame rate", .integer(range: 1...120, unit: "fps", optional: false),
                            help: "The video's own frame rate is kept up to this.", advanced: true),
            ]
        case "video-to-gif":
            return [
                OptionField("width", "Width", .integer(range: 120...1600, unit: "px", optional: false)),
                OptionField("fps", "Smoothness", .integer(range: 5...30, unit: "frames a second", optional: false)),
                OptionField("start", "Start at", .text(placeholder: "e.g. 0:05 (empty = beginning)", optional: false)),
                OptionField("end", "End at", .text(placeholder: "e.g. 0:12 (empty = end)", optional: false)),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.gif)),
                OptionField("loop", "Loop forever", .toggle),
            ]
        // Launch batch B
        case "convert-subtitles":
            return [
                OptionField("format", "Save as", .choice([
                    .init("auto", "Switch SRT and VTT"),
                    .init("srt", "SRT"),
                    .init("vtt", "WebVTT"),
                    .init("txt", "Plain text"),
                ]), help: "SRT plays in most video players; WebVTT is for web video. Plain text keeps only the words."),
            ]
        case "shift-subtitles":
            return [
                OptionField("mode", "Fix", .choice([
                    .init("shift", "Move by a time"),
                    .init("sync", "Line up with the video"),
                    .init("frameRate", "Frame-rate drift"),
                ]), help: "Use frame-rate drift when subtitles start right but get further off as the video plays."),
                OptionField("offset", "Move by", .text(placeholder: "e.g. +1.5 s (later) or -2 s (earlier)", optional: false),
                            visibleWhen: .init("mode", in: ["shift"])),
                OptionField("fromCue", "Starting from subtitle", .integer(range: 1...100_000, unit: nil, optional: false),
                            help: "1 moves them all.", visibleWhen: .init("mode", in: ["shift"])),
                OptionField("firstCue", "First subtitle", .integer(range: 1...100_000, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("firstTime", "Should appear at", .text(placeholder: "e.g. 00:01:23,450", optional: false),
                            help: "The time it's spoken in the video, from your video player.",
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("lastCue", "Second subtitle", .integer(range: 0...100_000, unit: "(0 = the last one)", optional: false),
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("lastTime", "Should appear at", .text(placeholder: "Empty = only move", optional: false),
                            help: "With a second point, the subtitles are also stretched to fit both.",
                            visibleWhen: .init("mode", in: ["sync"])),
                OptionField("frameRate", "Frame rates", .choice([
                    .init("25-23.976", "Made for 25 fps, video is 23.976"),
                    .init("23.976-25", "Made for 23.976 fps, video is 25"),
                    .init("25-24", "Made for 25 fps, video is 24"),
                    .init("24-25", "Made for 24 fps, video is 25"),
                    .init("24-23.976", "Made for 24 fps, video is 23.976"),
                    .init("23.976-24", "Made for 23.976 fps, video is 24"),
                    .init("30-29.97", "Made for 30 fps, video is 29.97"),
                    .init("29.97-30", "Made for 29.97 fps, video is 30"),
                ]), visibleWhen: .init("mode", in: ["frameRate"])),
            ]

        // Video editing (week 2)
        case "burn-subtitles":
            return [
                OptionField("subtitleFile", "Subtitles", .file(allowedExtensions: ["srt", "vtt"]),
                            help: "Or add the .srt or .vtt with the video. Empty uses the one added, or the one with the video's name in its folder."),
                OptionField("textSize", "Text size", .choice([
                    .init("small", "Small"),
                    .init("medium", "Medium"),
                    .init("large", "Large"),
                ])),
                OptionField("position", "Position", .choice([
                    .init("bottom", "Bottom"),
                    .init("top", "Top"),
                ]), help: "Top keeps clear of text already along the bottom of the picture."),
            ]
        case "merge-videos":
            return [
                OptionField("fit", "Different sizes", .choice([
                    .init("fit", "Show the whole picture"),
                    .init("fill", "Fill the frame"),
                ]), help: "Videos join in the order you add them, in the first video's size. Matching videos are joined without re-encoding."),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "change-speed":
            return [
                OptionField("speed", "Speed", .slider(range: 0.25...4, step: 0.25, lowLabel: "Slower", highLabel: "Faster"),
                            help: "2 is twice as fast, 0.5 is half speed."),
                OptionField("keepPitch", "Keep voices natural", .toggle,
                            help: "Off: faster sounds higher and slower sounds lower, like a tape."),
                OptionField("removeAudio", "Remove the sound (videos)", .toggle, advanced: true),
            ]
        case "replace-audio":
            return [
                OptionField("mode", "Sound", .choice([
                    .init("replace", "Replace it"),
                    .init("mix", "Add under it"),
                    .init("remove", "Remove it"),
                ]), help: "Add the video and the audio file together. The picture is copied as it is."),
                OptionField("audioFile", "Audio file", .file(allowedExtensions: ["m4a", "mp3", "wav", "aif", "aiff", "aac", "caf", "flac", "mp4", "mov"]),
                            help: "Or add it with the video.", visibleWhen: .init("mode", in: ["replace", "mix"])),
                OptionField("musicVolume", "Added audio volume", .slider(range: 0.05...1, step: 0.05, lowLabel: "Quiet", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["mix"])),
                OptionField("loop", "Repeat it if it's shorter than the video", .toggle, visibleWhen: .init("mode", in: ["replace", "mix"])),
                OptionField("fadeOut", "Fade it out at the end", .toggle, visibleWhen: .init("mode", in: ["replace", "mix"])),
            ]
        // 1.1 video batch B
        case "gif-to-video":
            return [
                OptionField("container", "File type", .choice(videoContainers)),
                OptionField("loops", "Play it", .integer(range: 1...100, unit: "times", optional: false),
                            help: "Repeats the animation inside the video, since most players don't loop."),
                OptionField("background", "Behind see-through parts", .color,
                            help: "Video can't be see-through, so this colour shows instead."),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
            ]
        case "fix-audio-sync":
            return [
                OptionField("offset", "Move the sound by", .text(placeholder: "e.g. -0.2 s (sound is late) or +0.2 s (sound is early)", optional: false),
                            help: "Minus plays the sound earlier, plus plays it later. Nothing is re-encoded."),
            ]
        case "loop-video":
            return [
                OptionField("mode", "Repeat", .choice([
                    .init("times", "A number of times"),
                    .init("length", "To a length"),
                ]), help: "Nothing is re-encoded, so it takes seconds."),
                OptionField("times", "Play it", .integer(range: 2...100, unit: "times", optional: false),
                            visibleWhen: .init("mode", in: ["times"])),
                OptionField("length", "Make it", .text(placeholder: "e.g. 0:30 or 10:00", optional: false),
                            help: "The last copy is cut short to land on this length.",
                            visibleWhen: .init("mode", in: ["length"])),
            ]
        case "extract-subtitles":
            return [
                OptionField("format", "Save as", .choice([
                    .init("srt", "SRT"),
                    .init("vtt", "WebVTT"),
                ]), help: "Each subtitle track becomes its own file, named with its language."),
                OptionField("includeCaptions", "Include closed captions", .toggle),
            ]
        case "translate-subtitles":
            return [
                OptionField("target", "Translate into", .choice([.init("system", "This Mac's language")] + translationLanguages),
                            help: "Apple's translation runs on this Mac. Each language is a one-time download."),
                OptionField("source", "From", .choice([.init("auto", "Work it out")] + translationLanguages), advanced: true),
            ]
        // Next 50: week 5
        case "reverse-media":
            return [
                OptionField("mode", "Play", .choice([
                    .init("reverse", "Backwards"),
                    .init("boomerang", "Forwards, then backwards"),
                ]), help: "Videos and sound files alike. Long videos need some free disk space for a moment while they're reversed."),
                OptionField("keepSound", "Keep the sound (backwards too)", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
            ]
        case "audiogram":
            return [
                OptionField("shape", "Shape", .choice([
                    .init("story", "9:16 Story"),
                    .init("square", "1:1 Square"),
                    .init("wide", "16:9 Wide"),
                ])),
                OptionField("style", "Waveform", .choice([
                    .init("bars", "Bars"),
                    .init("wave", "Wave"),
                ])),
                OptionField("showTitle", "Show a title", .toggle),
                OptionField("title", "Title", .text(placeholder: "The file's name", optional: false),
                            visibleWhen: .init("showTitle", in: ["true"])),
                OptionField("captions", "Captions of the speech", .toggle,
                            help: "Made on this Mac with the speech model in System Settings › Keyboard › Dictation. Without it, the video is made without captions."),
                OptionField("background", "Background", .color),
                OptionField("waveColor", "Waveform and progress", .color),
                OptionField("backgroundImage", "Background picture", .file(allowedExtensions: ["jpg", "jpeg", "png", "heic", "webp", "tiff"]),
                            help: "Darkened so the words stay readable. Leave empty for the colour.", advanced: true),
                OptionField("language", "Speech language", .text(placeholder: "This Mac's language, or e.g. en-US", optional: false),
                            advanced: true, visibleWhen: .init("captions", in: ["true"])),
            ]
        case "photos-to-video":
            return [
                OptionField("shape", "Shape", .choice([
                    .init("wide", "16:9"),
                    .init("story", "9:16"),
                    .init("square", "1:1"),
                ]), help: "Photos play in the order you add them. Add a song with them for music."),
                OptionField("secondsPerPhoto", "Each photo shows for", .slider(range: 0.5...10, step: 0.5, lowLabel: "0.5 s", highLabel: "10 s")),
                OptionField("crossfade", "Fade between photos", .toggle),
                OptionField("zoom", "Slow zoom (Ken Burns)", .toggle),
                OptionField("framing", "Photos", .choice([
                    .init("fill", "Fill the frame"),
                    .init("fit", "Show the whole photo"),
                ])),
                OptionField("musicFile", "Music", .file(allowedExtensions: ["m4a", "mp3", "wav", "aif", "aiff", "aac", "caf", "flac"]),
                            help: "Or add it with the photos. It repeats to fill the slideshow."),
                OptionField("fadeOutMusic", "Fade the music out at the end", .toggle),
                OptionField("outputName", "File name", .text(placeholder: "Named after the first photo", optional: false), advanced: true),
            ]

        // Launch batch A
        case "screen-recording-to-mp4":
            return [
                OptionField("quality", "Quality", .choice([
                    .init("small", "Small"),
                    .init("balanced", "Balanced"),
                    .init("sharp", "Sharp"),
                ]), help: "Small is up to 1080p at 15 fps, Balanced up to 1440p at 30 fps, Sharp keeps the full resolution."),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.video),
                            help: "Each recording comes out under this size."),
                OptionField("keepAudio", "Keep audio", .toggle),
                OptionField("codec", "Format", .choice(videoCodecs), advanced: true),
            ]
        case "split-video":
            return [
                OptionField("mode", "Split", .choice([
                    .init("duration", "By length"),
                    .init("count", "Into equal parts"),
                    .init("size", "By size"),
                ]), help: "Nothing is re-encoded, so cuts land on the nearest keyframe."),
                OptionField("partLength", "Each part", .text(placeholder: "e.g. 10:00 or 90", optional: false),
                            visibleWhen: .init("mode", in: ["duration"])),
                OptionField("parts", "Number of parts", .integer(range: 2...100, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["count"])),
                OptionField("maxPartSize", "Each part under", .sizeTarget(SizeTargets.video),
                            visibleWhen: .init("mode", in: ["size"])),
            ]
        case "rotate-flip-video":
            return [
                OptionField("rotate", "Rotate", .choice([
                    .init("none", "None"),
                    .init("left", "Left 90°"),
                    .init("right", "Right 90°"),
                    .init("180", "180°"),
                ]), help: "Rotating is lossless and takes seconds."),
                OptionField("flip", "Flip", .choice([
                    .init("none", "None"),
                    .init("horizontal", "Left to right"),
                    .init("vertical", "Top to bottom"),
                ]), help: "Flipping re-encodes the video."),
            ]
        case "extract-frames":
            return [
                OptionField("mode", "Save", .choice([
                    .init("interval", "Every few seconds"),
                    .init("count", "A number of frames"),
                    .init("times", "At chosen times"),
                ])),
                OptionField("every", "Every", .integer(range: 1...3600, unit: "seconds", optional: false),
                            visibleWhen: .init("mode", in: ["interval"])),
                OptionField("count", "Frames", .integer(range: 1...1000, unit: nil, optional: false),
                            help: "Spread evenly through the video.", visibleWhen: .init("mode", in: ["count"])),
                OptionField("times", "Times", .text(placeholder: "e.g. 0:12, 1:03", optional: false),
                            visibleWhen: .init("mode", in: ["times"])),
                OptionField("format", "Save as", .choice([
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                ])),
                OptionField("maxWidth", "Width at most", .integer(range: 16...8000, unit: "px", optional: true),
                            help: "Empty keeps the video's own size.", advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg"])),
            ]
        case "media-info":
            return [
                OptionField("saveReport", "Save the report as a text file", .toggle,
                            help: "The report is always shown in the results. The file itself is never changed."),
            ]

        // MARK: Audio
        case "extract-audio":
            return [
                OptionField("format", "Save as", .choice([
                    .init("m4a", "M4A (small)"),
                    .init("wav", "WAV"),
                    .init("aiff", "AIFF"),
                ]), help: "M4A keeps the original sound without re-encoding when it can."),
            ]
        case "convert-audio":
            return [
                OptionField("format", "Save as", .choice([
                    .init("m4a", "M4A (AAC)"),
                    .init("wav", "WAV"),
                    .init("aiff", "AIFF"),
                    .init("flac", "FLAC"),
                    .init("alac", "Apple Lossless"),
                ])),
                OptionField("bitrate", "Quality", .integer(range: 64...320, unit: "kbps", optional: false),
                            help: "256 kbps sounds like the original for nearly everyone.",
                            visibleWhen: .init("format", in: ["m4a"])),
            ]
        // Launch batch B
        case "compress-audio":
            return [
                OptionField("profile", "Made for", .choice([
                    .init("voice", "Voice"),
                    .init("music", "Music"),
                    .init("smallest", "Smallest"),
                ]), help: "Voice suits memos, talks and podcasts. Smallest keeps speech clear but sounds flat."),
                OptionField("fitUnder", "Fit under", .sizeTarget([SizeTargets.email, SizeTargets.mb10, SizeTargets.mb5, SizeTargets.mb2]),
                            help: "Lowers the quality until each file fits."),
                OptionField("channels", "Channels", .choice([
                    .init("auto", "Automatic"),
                    .init("mono", "Mono"),
                    .init("stereo", "Stereo"),
                ]), advanced: true),
                OptionField("bitrate", "Quality", .integer(range: 16...320, unit: "kbps", optional: true),
                            help: "Empty uses the setting above.", advanced: true),
                OptionField("sampleRate", "Sample rate", .integer(range: 8_000...48_000, unit: "Hz", optional: true),
                            help: "Empty uses the setting above. Never higher than the original.", advanced: true),
            ]
        case "merge-audio":
            return [
                OptionField("transition", "Between files", .choice([
                    .init("none", "Nothing"),
                    .init("gap", "Silence"),
                    .init("crossfade", "Crossfade"),
                ])),
                OptionField("seconds", "Length", .slider(range: 0.5...10, step: 0.5, lowLabel: "0.5 s", highLabel: "10 s"),
                            visibleWhen: .init("transition", in: ["gap", "crossfade"])),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "transcribe":
            return [
                OptionField("txt", "Save the text (.txt)", .toggle),
                OptionField("timestamps", "Start each line with its time", .toggle, visibleWhen: .init("txt", in: ["true"])),
                OptionField("srt", "Save subtitles (.srt)", .toggle),
                OptionField("vtt", "Save web subtitles (.vtt)", .toggle),
                OptionField("language", "Language", .text(placeholder: "This Mac's language, or e.g. en-US, fr-FR", optional: false),
                            help: "Add speech languages in System Settings › Keyboard › Dictation.", advanced: true),
            ]
        case "edit-audio-tags":
            return [
                OptionField("title", "Title", .text(placeholder: "Keep", optional: false),
                            help: "Leave a field empty to keep what each file has. Run with all fields empty to see the tags."),
                OptionField("artist", "Artist", .text(placeholder: "Keep", optional: false)),
                OptionField("album", "Album", .text(placeholder: "Keep", optional: false)),
                OptionField("albumArtist", "Album artist", .text(placeholder: "Keep", optional: false), advanced: true),
                OptionField("year", "Year", .text(placeholder: "Keep", optional: false)),
                OptionField("track", "Track", .text(placeholder: "Keep, or e.g. 3 or 3/12", optional: false), advanced: true),
                OptionField("genre", "Genre", .text(placeholder: "Keep", optional: false), advanced: true),
                OptionField("comment", "Comment", .text(placeholder: "Keep", optional: false), advanced: true),
                OptionField("artwork", "Cover art", .file(allowedExtensions: ["jpg", "jpeg", "png", "heic", "tiff", "webp"])),
                OptionField("removeArtwork", "Remove cover art", .toggle),
                OptionField("coverFromFolder", "Use cover.jpg from each file's folder", .toggle, advanced: true),
                OptionField("titleFromFileName", "Title from the file name", .toggle, help: "“03 - Song.mp3” becomes “Song”."),
                OptionField("trackFromFileName", "Track number from the file name", .toggle),
            ]
        case "ringtone-maker":
            return [
                OptionField("seconds", "Length", .slider(range: 5...40, step: 1, lowLabel: "5 s", highLabel: "40 s"),
                            help: "iPhone plays ringtones up to 40 seconds, text tones up to 30."),
                OptionField("start", "Start at", .text(placeholder: "The liveliest part, or e.g. 1:05", optional: false)),
                OptionField("fadeIn", "Fade in", .slider(range: 0...5, step: 0.5, lowLabel: "None", highLabel: "5 s")),
                OptionField("fadeOut", "Fade out", .slider(range: 0...5, step: 0.5, lowLabel: "None", highLabel: "5 s")),
            ]
        case "text-to-speech":
            return [
                OptionField("voice", "Voice", .text(placeholder: "Best for the language, or e.g. Daniel", optional: false),
                            help: "Add voices in System Settings › Accessibility › Spoken Content."),
                OptionField("speed", "Speed", .slider(range: 0.5...2, step: 0.1, lowLabel: "Slower", highLabel: "Faster")),
                OptionField("readHeadings", "Read the headings", .toggle),
            ]
        case "make-audiobook":
            return [
                OptionField("title", "Title", .text(placeholder: "From the files", optional: false)),
                OptionField("author", "Author", .text(placeholder: "From the files", optional: false)),
                OptionField("artwork", "Cover art", .file(allowedExtensions: ["jpg", "jpeg", "png", "heic", "tiff", "webp"])),
                OptionField("voice", "Voice for documents", .text(placeholder: "Best for the language, or e.g. Daniel", optional: false),
                            help: "Audio files are used as they are; documents are read aloud."),
                OptionField("speed", "Reading speed", .slider(range: 0.5...2, step: 0.1, lowLabel: "Slower", highLabel: "Faster")),
                OptionField("readHeadings", "Read chapter headings", .toggle, advanced: true),
                OptionField("outputName", "File name", .text(placeholder: "The title", optional: false), advanced: true),
            ]
        // Audio batch A
        case "clean-up-audio":
            return [
                OptionField("method", "Noise", .choice([
                    .init("auto", "Automatic"),
                    .init("voiceIsolation", "Isolate the voice (Apple)"),
                    .init("noiseReduction", "Reduce steady noise"),
                    .init("off", "Leave it"),
                ]), help: "Automatic uses this Mac's voice isolation when it has it. Isolating the voice also removes music; "
                    + "reducing steady noise suits fans, hiss and air conditioning."),
                OptionField("strength", "Strength", .choice([
                    .init("light", "Light"),
                    .init("medium", "Medium"),
                    .init("strong", "Strong"),
                ]), visibleWhen: .init("method", in: ["auto", "voiceIsolation", "noiseReduction"])),
                OptionField("hum", "Mains hum", .choice([
                    .init("auto", "Find it"),
                    .init("50", "50 Hz (UK, Europe)"),
                    .init("60", "60 Hz (US)"),
                    .init("off", "Leave it"),
                ]), help: "The low buzz from mains power and cheap cables."),
                OptionField("removeRumble", "Cut rumble under 80 Hz", .toggle,
                            help: "Traffic, handling noise and wind. Voices are left alone.", advanced: true),
            ]
        case "normalise-loudness":
            return [
                OptionField("target", "Loudness", .choice([
                    .init("podcast", "Podcast (−16 LUFS)"),
                    .init("streaming", "Streaming (−14 LUFS)"),
                    .init("broadcast", "Broadcast (−23 LUFS)"),
                    .init("custom", "Custom"),
                ]), help: "Measured the way streaming services and broadcasters do (ITU-R BS.1770)."),
                OptionField("loudness", "Target", .integer(range: -40 ... -5, unit: "LUFS", optional: false),
                            visibleWhen: .init("target", in: ["custom"])),
                OptionField("peakLimit", "Peaks no higher than", .slider(range: -9...0, step: 0.5, lowLabel: "−9 dBTP", highLabel: "0 dBTP"),
                            help: "−1 dBTP leaves room for MP3 and AAC encoders.", advanced: true),
            ]
        case "split-audio":
            return [
                OptionField("mode", "Split", .choice([
                    .init("duration", "By length"),
                    .init("count", "Into equal parts"),
                    .init("size", "By size"),
                    .init("silence", "At pauses"),
                ]), help: "WAV, AIFF and FLAC are cut exactly; M4A is copied without re-encoding."),
                OptionField("partLength", "Each part", .text(placeholder: "e.g. 10:00 or 90", optional: false),
                            visibleWhen: .init("mode", in: ["duration"])),
                OptionField("parts", "Number of parts", .integer(range: 2...100, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["count"])),
                OptionField("maxPartSize", "Each part under", .sizeTarget([SizeTargets.mb25, SizeTargets.email, SizeTargets.discord,
                                                                            SizeTargets.mb10, SizeTargets.mb5]),
                            visibleWhen: .init("mode", in: ["size"])),
                OptionField("minSilence", "Pauses of at least", .slider(range: 0.5...10, step: 0.5, lowLabel: "0.5 s", highLabel: "10 s"),
                            visibleWhen: .init("mode", in: ["silence"])),
                OptionField("threshold", "Quieter than", .integer(range: -80 ... -10, unit: "dB", optional: false),
                            help: "Raise it (e.g. −35 dB) if the background is noisy.", advanced: true,
                            visibleWhen: .init("mode", in: ["silence"])),
                OptionField("minPartLength", "Shortest part", .integer(range: 1...3600, unit: "seconds", optional: false),
                            advanced: true, visibleWhen: .init("mode", in: ["silence"])),
            ]
        case "remove-silences":
            return [
                OptionField("minSilence", "Cut pauses longer than", .slider(range: 0.3...10, step: 0.1, lowLabel: "0.3 s", highLabel: "10 s")),
                OptionField("padding", "Keep either side", .slider(range: 0...2, step: 0.05, lowLabel: "None", highLabel: "2 s"),
                            help: "A little of each pause stays so speech doesn't run together."),
                OptionField("threshold", "Quieter than", .integer(range: -80 ... -10, unit: "dB", optional: false),
                            help: "Raise it (e.g. −35 dB) if the background is noisy. Videos are re-encoded so every cut is exact.",
                            advanced: true),
            ]
        // Next 50: week 5
        case "audio-eq":
            let custom = OptionField.Condition("curve", in: ["custom"])
            return [
                OptionField("curve", "Sound", .choice([
                    .init("bassBoost", "Bass boost"),
                    .init("trebleBoost", "Treble boost"),
                    .init("voiceClarity", "Voice clarity"),
                    .init("smallSpeakers", "Phone or laptop speaker"),
                    .init("reduceHarshness", "Reduce harshness"),
                    .init("custom", "Custom"),
                ]), help: "Works on songs, recordings and videos (the picture is copied as it is)."),
                OptionField("strength", "Strength", .slider(range: 0.25...2, step: 0.05, lowLabel: "Subtle", highLabel: "Strong"),
                            visibleWhen: .init("curve", in: ["bassBoost", "trebleBoost", "voiceClarity", "smallSpeakers", "reduceHarshness"])),
                OptionField("bass", "Bass", .slider(range: -12...12, step: 0.5, lowLabel: "−12 dB", highLabel: "+12 dB"), visibleWhen: custom),
                OptionField("mid", "Middle", .slider(range: -12...12, step: 0.5, lowLabel: "−12 dB", highLabel: "+12 dB"), visibleWhen: custom),
                OptionField("treble", "Treble", .slider(range: -12...12, step: 0.5, lowLabel: "−12 dB", highLabel: "+12 dB"), visibleWhen: custom),
                OptionField("preventClipping", "Prevent clipping", .toggle,
                            help: "Turns the level down where a boost would distort, and holds the loudest peaks under −1 dB.", advanced: true),
            ]
        case "change-pitch":
            return [
                OptionField("semitones", "Move by", .integer(range: -12...12, unit: "semitones", optional: false),
                            help: "Higher or lower without changing the speed or length. 12 semitones is an octave."),
                OptionField("cents", "Fine tune", .integer(range: -100...100, unit: "cents", optional: false),
                            help: "100 cents is one semitone.", advanced: true),
            ]

        // MARK: Images
        case "compress-images":
            return [
                OptionField("level", "Strength", .choice(qualityLevels)),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.image),
                            help: "Lowers quality, then size, until each image fits."),
                OptionField("metadata", "Metadata", .choice(metadataPolicies),
                            help: "Location and camera details. Removing them also saves a little space."),
                OptionField("maxLongEdge", "Longest side at most", .integer(range: 0...20000, unit: "px (0 = keep)", optional: false),
                            advanced: true),
            ]
        case "convert-images":
            return [
                OptionField("format", "Save as", .choice(imageFormats)),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            visibleWhen: .init("format", in: ["jpeg", "heic", "webp"])),
                OptionField("background", "Fill transparent areas with", .color,
                            help: "JPG has no transparency.", visibleWhen: .init("format", in: ["jpeg"])),
                OptionField("maxLongEdge", "Longest side at most", .integer(range: 0...20000, unit: "px (0 = keep)", optional: false),
                            advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
                OptionField("suffix", "Add to file names", .text(placeholder: "e.g. -converted (empty = same name)", optional: false),
                            advanced: true),
            ]
        case "resize-images":
            return [
                OptionField("mode", "Resize by", .choice([
                    .init("longEdge", "Longest side"),
                    .init("percent", "Percentage"),
                    .init("fit", "Fit inside"),
                    .init("fill", "Fill and crop"),
                ])),
                OptionField("longEdge", "Longest side", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["longEdge"])),
                OptionField("percent", "Scale to", .integer(range: 1...400, unit: "%", optional: false),
                            visibleWhen: .init("mode", in: ["percent"])),
                OptionField("width", "Width", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["fit", "fill"])),
                OptionField("height", "Height", .integer(range: 16...20000, unit: "px", optional: false),
                            visibleWhen: .init("mode", in: ["fit", "fill"])),
                OptionField("allowUpscale", "Allow making images bigger", .toggle, advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "remove-background":
            return [
                OptionField("background", "Background", .choice([
                    .init("transparent", "Transparent"),
                    .init("white", "White"),
                    .init("black", "Black"),
                ])),
                OptionField("cropToSubject", "Crop to the subject", .toggle),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG"),
                    .init("heic", "HEIC"),
                    .init("jpeg", "JPG"),
                ]), help: "Transparency needs PNG or HEIC.", advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg", "heic"])),
            ]
        case "extract-text":
            return [
                OptionField("pages", "PDF pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("fast", "Faster, less accurate", .toggle),
                OptionField("useEmbeddedText", "Use a PDF's own text when it has some", .toggle,
                            help: "Exact and much faster than reading the page image.", advanced: true),
            ]
        case "remove-metadata":
            return [
                OptionField("mode", "Remove", .choice([
                    .init("stripAll", "Everything"),
                    .init("stripLocation", "Location only"),
                ])),
                OptionField("pdfTitle", "New PDF title", .text(placeholder: "Leave empty to clear it", optional: false), advanced: true),
                OptionField("pdfAuthor", "New PDF author", .text(placeholder: "Leave empty to clear it", optional: false), advanced: true),
            ]
        // Launch batch C
        case "watermark":
            return [
                OptionField("kind", "Watermark", .choice([
                    .init("text", "Text"),
                    .init("logo", "Logo"),
                ])),
                OptionField("text", "Text", .text(placeholder: "e.g. © Jane Doe 2026", optional: false),
                            visibleWhen: .init("kind", in: ["text"])),
                OptionField("textSize", "Text size", .integer(range: 1...50, unit: "% of the shorter side", optional: false),
                            visibleWhen: .init("kind", in: ["text"])),
                OptionField("color", "Colour", .color, visibleWhen: .init("kind", in: ["text"])),
                OptionField("logoPath", "Logo", .file(allowedExtensions: ["png", "jpg", "jpeg", "heic", "tiff", "webp"]),
                            help: "A PNG with a transparent background looks best.", visibleWhen: .init("kind", in: ["logo"])),
                OptionField("logoSize", "Logo size", .integer(range: 1...100, unit: "% of the shorter side", optional: false),
                            visibleWhen: .init("kind", in: ["logo"])),
                OptionField("position", "Position", .choice([
                    .init("bottomRight", "Bottom right"),
                    .init("bottomLeft", "Bottom left"),
                    .init("topRight", "Top right"),
                    .init("topLeft", "Top left"),
                    .init("center", "Centre"),
                    .init("tiled", "Tiled across"),
                ])),
                OptionField("opacity", "Opacity", .slider(range: 0.05...1, step: 0.05, lowLabel: "Faint", highLabel: "Solid")),
                OptionField("margin", "Distance from the edge", .integer(range: 0...40, unit: "% of the shorter side", optional: false),
                            advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC images.", advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "crop-images":
            return [
                OptionField("mode", "Crop by", .choice([
                    .init("aspect", "Shape"),
                    .init("customAspect", "Custom shape"),
                    .init("edges", "Trim edges"),
                    .init("trimBorders", "Remove plain borders"),
                ])),
                OptionField("aspect", "Shape", .choice([
                    .init("1:1", "Square 1:1"),
                    .init("4:5", "Portrait 4:5"),
                    .init("16:9", "Widescreen 16:9"),
                    .init("9:16", "Vertical 9:16"),
                    .init("3:2", "Photo 3:2"),
                    .init("4:3", "Classic 4:3"),
                ]), visibleWhen: .init("mode", in: ["aspect"])),
                OptionField("customRatio", "Width to height", .text(placeholder: "e.g. 1.91:1 or 2:3", optional: false),
                            visibleWhen: .init("mode", in: ["customAspect"])),
                OptionField("anchor", "Keep", .choice([
                    .init("center", "Centre"),
                    .init("top", "Top"),
                    .init("bottom", "Bottom"),
                    .init("left", "Left"),
                    .init("right", "Right"),
                ]), help: "Which part of each image to keep.", visibleWhen: .init("mode", in: ["aspect", "customAspect"])),
                OptionField("unit", "Measure in", .choice([
                    .init("pixels", "Pixels"),
                    .init("percent", "Percent"),
                ]), visibleWhen: .init("mode", in: ["edges"])),
                OptionField("top", "Top", .integer(range: 0...20000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["edges"])),
                OptionField("bottom", "Bottom", .integer(range: 0...20000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["edges"])),
                OptionField("left", "Left", .integer(range: 0...20000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["edges"])),
                OptionField("right", "Right", .integer(range: 0...20000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["edges"])),
                OptionField("tolerance", "Colour tolerance", .integer(range: 0...100, unit: "%", optional: false),
                            help: "Higher also removes borders that aren't perfectly even, like on scans.",
                            visibleWhen: .init("mode", in: ["trimBorders"])),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC, which are saved again. Other formats lose nothing.", advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "rotate-flip-images":
            return [
                OptionField("action", "Action", .choice([
                    .init("rotateRight", "Rotate right 90°"),
                    .init("rotateLeft", "Rotate left 90°"),
                    .init("rotate180", "Rotate 180°"),
                    .init("flipHorizontal", "Flip left to right"),
                    .init("flipVertical", "Flip upside down"),
                    .init("fixOrientation", "Fix sideways photos"),
                ]), help: "Fix sideways photos makes the pixels upright, for apps and websites that ignore the orientation tag."),
                OptionField("method", "How", .choice([
                    .init("automatic", "Automatic"),
                    .init("tagOnly", "Change the orientation tag only (lossless)"),
                    .init("pixels", "Rotate the pixels"),
                ]), help: "Automatic changes the tag for JPG and HEIC, which keeps their quality, and rotates the pixels of other formats.",
                            visibleWhen: .init("action", in: ["rotateRight", "rotateLeft", "rotate180", "flipHorizontal", "flipVertical"])),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC when the pixels are rotated.", advanced: true),
            ]
        case "combine-images":
            return [
                OptionField("layout", "Layout", .choice([
                    .init("sideBySide", "Side by side"),
                    .init("stacked", "Stacked"),
                    .init("grid", "Grid"),
                ])),
                OptionField("columns", "Columns", .integer(range: 1...20, unit: nil, optional: false),
                            visibleWhen: .init("layout", in: ["grid"])),
                OptionField("matchSize", "Make them the same size", .toggle,
                            help: "Same height side by side, same width stacked or in a grid. Larger images are scaled down."),
                OptionField("spacing", "Spacing", .integer(range: 0...500, unit: "px", optional: false)),
                OptionField("background", "Background", .color),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG"),
                    .init("jpeg", "JPG"),
                ])),
                OptionField("order", "Order", .choice([
                    .init("given", "As added"),
                    .init("name", "By name"),
                    .init("date", "By date"),
                ]), advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg"])),
                OptionField("maxLongEdge", "Longest side at most", .integer(range: 0...20000, unit: "px (0 = keep)", optional: false),
                            advanced: true),
                OptionField("outputName", "File name", .text(placeholder: "e.g. before-after (empty = first image's name)", optional: false),
                            advanced: true),
            ]

        // Images batch
        case "blur-faces":
            return [
                OptionField("style", "Hide with", .choice(obscureStyles)),
                OptionField("cover", "Cover", .choice([
                    .init("head", "Whole head"),
                    .init("face", "Face only"),
                ]), help: "Whole head also hides hair and ears, which can give someone away."),
                OptionField("metadata", "Metadata", .choice(metadataPolicies),
                            help: "For photos. Location can say where someone lives."),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC photos.", advanced: true),
            ]
        case "redact-image":
            return [
                OptionField("mode", "Redact", .choice([
                    .init("text", "Words and details"),
                    .init("area", "An area"),
                ])),
                OptionField("emails", "Email addresses", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("phoneNumbers", "Phone numbers", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("cardNumbers", "Card numbers", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("terms", "Words to hide", .text(placeholder: "e.g. Jane Smith, 4521 (commas between)", optional: false),
                            visibleWhen: .init("mode", in: ["text"])),
                OptionField("style", "Hide with", .choice(obscureStyles),
                            help: "Black boxes are safest: pixelated or blurred text can sometimes be guessed back."),
                OptionField("areaX", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaY", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaWidth", "Width", .slider(range: 0.01...1, step: 0.01, lowLabel: "Narrow", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaHeight", "Height", .slider(range: 0.01...1, step: 0.01, lowLabel: "Short", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("matchCase", "Match upper and lower case", .toggle, advanced: true,
                            visibleWhen: .init("mode", in: ["text"])),
                OptionField("wholeWords", "Whole words only", .toggle, help: "So “Ann” doesn't also hide part of “Annual”.",
                            advanced: true, visibleWhen: .init("mode", in: ["text"])),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "upscale-image":
            return [
                OptionField("scale", "Make it", .choice([
                    .init("2", "2× larger"),
                    .init("3", "3× larger"),
                    .init("4", "4× larger"),
                ])),
                OptionField("sharpen", "Sharpen", .choice([
                    .init("off", "Off"),
                    .init("gentle", "Gentle"),
                    .init("normal", "Normal"),
                    .init("strong", "Strong"),
                ]), help: "Strong suits screenshots, text and drawings; gentle suits faces."),
                OptionField("reduceNoise", "Smooth out JPG noise first", .toggle,
                            help: "For old or heavily compressed photos, so the blocks aren't enlarged too."),
                OptionField("format", "Save as", .choice([
                    .init("keep", "Same as original"),
                    .init("png", "PNG"),
                    .init("jpeg", "JPG"),
                    .init("heic", "HEIC"),
                ]), advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC.", advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "compress-gif":
            return [
                OptionField("level", "Strength", .choice(qualityLevels),
                            help: "Stronger uses fewer colours and leaves out tiny changes between frames."),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.gifCompress),
                            help: "Makes it smaller, then drops frames and colours, until it fits."),
                OptionField("frames", "Frames", .choice([
                    .init("all", "Keep all"),
                    .init("half", "Every second"),
                    .init("third", "Every third"),
                ]), help: "Dropped frames' time goes to the ones kept, so the GIF plays at the same speed."),
                OptionField("maxWidth", "Width at most", .integer(range: 0...4000, unit: "px (0 = keep)", optional: false)),
                OptionField("colours", "Colours", .integer(range: 2...256, unit: nil, optional: true),
                            help: "Empty lets the strength decide.", advanced: true),
                OptionField("dither", "Smooth colour bands (dither)", .toggle,
                            help: "Smoother gradients on photos, but a bigger file.", advanced: true),
            ]
        case "qr-code-maker":
            return [
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG"),
                    .init("svg", "SVG"),
                    .init("both", "PNG and SVG"),
                ]), help: "SVG stays sharp at any size, for print."),
                OptionField("size", "Size", .integer(range: 64...4096, unit: "px", optional: false),
                            visibleWhen: .init("format", in: ["png", "both"])),
                OptionField("errorCorrection", "Error correction", .choice([
                    .init("L", "Low"),
                    .init("M", "Medium"),
                    .init("Q", "High"),
                    .init("H", "Highest"),
                ]), help: "Higher still scans when part of the code is dirty or covered by a logo, but makes it denser."),
                OptionField("foreground", "Code colour", .color),
                OptionField("transparentBackground", "Transparent background", .toggle),
                OptionField("background", "Background", .color, visibleWhen: .init("transparentBackground", in: ["false"])),
                OptionField("margin", "Border", .integer(range: 0...16, unit: "squares", optional: false),
                            help: "Most scanners need 4.", advanced: true),
                OptionField("onePerLine", "One code per line of a text file", .toggle,
                            help: "Off makes a single code of the whole file.", advanced: true),
            ]
        case "scan-codes":
            return [
                OptionField("saveAs", "Save as", .choice([
                    .init("csv", "Spreadsheet (CSV)"),
                    .init("txt", "Plain text"),
                ])),
                OptionField("pages", "PDF pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("outputName", "File name", .text(placeholder: "Scanned Codes", optional: false), advanced: true),
            ]
        // Next 50: week 1
        case "barcode-maker":
            return [
                OptionField("symbology", "Type", .choice([
                    .init("code128", "Code 128 (labels, shipping)"),
                    .init("ean13", "EAN-13 (products)"),
                    .init("upca", "UPC-A (US products)"),
                    .init("ean8", "EAN-8 (small products)"),
                    .init("code39", "Code 39 (older systems)"),
                    .init("pdf417", "PDF417 (tickets, IDs)"),
                    .init("aztec", "Aztec (tickets, phones)"),
                ]), help: "EAN and UPC take digits only; the check digit is added for you, or checked if you type it. Shop barcodes need numbers registered with GS1."),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG"),
                    .init("svg", "SVG"),
                    .init("pdf", "PDF"),
                ]), help: "SVG and PDF stay sharp at any size, for print."),
                OptionField("moduleWidth", "Bar width", .integer(range: 1...40, unit: "px", optional: false),
                            help: "The thinnest bar. 4 prints at about 0.34 mm, the standard size for EAN."),
                OptionField("height", "Bar height", .integer(range: 20...4000, unit: "px", optional: false),
                            visibleWhen: .init("symbology", in: ["code128", "ean13", "upca", "ean8", "code39"])),
                OptionField("showText", "Show the text under the bars", .toggle,
                            visibleWhen: .init("symbology", in: ["code128", "ean13", "upca", "ean8", "code39"])),
                OptionField("foreground", "Bar colour", .color),
                OptionField("transparentBackground", "Transparent background", .toggle),
                OptionField("background", "Background", .color, visibleWhen: .init("transparentBackground", in: ["false"])),
                OptionField("checkDigit", "Add a check character", .toggle, advanced: true,
                            visibleWhen: .init("symbology", in: ["code39"])),
                OptionField("onePerLine", "One code per line of a text file", .toggle,
                            help: "Off makes a single PDF417 or Aztec code of the whole file.", advanced: true),
            ]

        // Next 50: week 4
        case "passport-photo":
            return [
                OptionField("country", "Photo for", .choice(PassportPhoto.specs.map { OptionField.Choice($0.id, "\($0.name) (\($0.sizeText))") }),
                            help: "Sets the size, how big the head is and where the eyes go. Check the latest rules on your government's site before you apply."),
                OptionField("background", "Background", .choice([
                    .init("rules", "What the rules ask for"),
                    .init("white", "White"),
                    .init("lightgrey", "Light grey"),
                    .init("keep", "Keep the photo's own"),
                ]), help: "The person is cut out and put on a plain background."),
                OptionField("sheet", "Print sheet", .choice([
                    .init("4x6", "4 × 6 in photo print (JPG)"),
                    .init("a4", "A4 to print at home (PDF)"),
                    .init("none", "None, just the photo"),
                ]), help: "Copies to cut out. A 4 × 6 print costs little at any photo counter."),
                OptionField("cutLines", "Lines to cut along", .toggle, visibleWhen: .init("sheet", in: ["4x6", "a4"])),
                OptionField("dpi", "Resolution", .integer(range: 300...600, unit: "DPI", optional: false), advanced: true),
            ]
        case "enhance-photos":
            return [
                OptionField("effect", "Effect", .choice([
                    .init("auto", "Auto enhance"),
                    .init("bw", "Black & white"),
                    .init("noir", "Noir (high contrast)"),
                    .init("sepia", "Sepia"),
                    .init("invert", "Invert colours"),
                    .init("warmer", "Warmer"),
                    .init("cooler", "Cooler"),
                ]), help: "Auto enhance fixes brightness, contrast and colour for each photo on its own."),
                OptionField("strength", "Strength", .slider(range: 0.1...1, step: 0.05, lowLabel: "Subtle", highLabel: "Full")),
                OptionField("format", "Save as", .choice([
                    .init("keep", "Same as original"),
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                    .init("heic", "HEIC"),
                ]), advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC.", advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "split-image":
            return [
                OptionField("mode", "Split into", .choice([
                    .init("grid", "Tiles"),
                    .init("poster", "Pages to print large (PDF)"),
                ])),
                OptionField("rows", "Rows", .integer(range: 1...20, unit: nil, optional: false), visibleWhen: .init("mode", in: ["grid"])),
                OptionField("columns", "Columns", .integer(range: 1...20, unit: nil, optional: false), visibleWhen: .init("mode", in: ["grid"])),
                OptionField("tileShape", "Tile shape", .choice([
                    .init("square", "Square"),
                    .init("portrait", "Portrait 4:5"),
                    .init("any", "Keep the picture's shape"),
                ]), help: "Square and portrait trim the picture around its centre so every tile is that shape.",
                            visibleWhen: .init("mode", in: ["grid"])),
                OptionField("numbering", "Name tiles", .choice([
                    .init("post", "In posting order (Instagram)"),
                    .init("reading", "By row and column"),
                ]), help: "Instagram shows the newest post first, so post-1, the bottom-right tile, goes up first.",
                            visibleWhen: .init("mode", in: ["grid"])),
                OptionField("paper", "Paper", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ]), visibleWhen: .init("mode", in: ["poster"])),
                OptionField("pagesAcross", "Pages across", .integer(range: 1...10, unit: "pages", optional: false),
                            help: "How wide the poster is; the height follows the picture's shape.", visibleWhen: .init("mode", in: ["poster"])),
                OptionField("overlap", "Overlap", .integer(range: 0...50, unit: "mm", optional: false),
                            help: "Each page repeats this much of the next, to trim and glue.", visibleWhen: .init("mode", in: ["poster"])),
                OptionField("margin", "Printer margin", .integer(range: 0...30, unit: "mm", optional: false), advanced: true,
                            visibleWhen: .init("mode", in: ["poster"])),
                OptionField("format", "Save tiles as", .choice([
                    .init("keep", "Same as original"),
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                ]), advanced: true, visibleWhen: .init("mode", in: ["grid"])),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("mode", in: ["grid"])),
            ]

        // Launch batch A
        case "images-to-gif":
            return [
                OptionField("frameDelay", "Each image shows for", .slider(range: 0.05...3, step: 0.05, lowLabel: "Faster", highLabel: "Slower"),
                            help: "In seconds. Images play in the order you added them."),
                OptionField("maxWidth", "Width at most", .integer(range: 16...4000, unit: "px", optional: false)),
                OptionField("loop", "Loop forever", .toggle, help: "Off plays it once."),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.gif),
                            help: "Makes the GIF smaller, then uses fewer colours, until it fits."),
                OptionField("outputName", "File name", .text(placeholder: "Named after the first image", optional: false), advanced: true),
            ]

        // MARK: PDF
        case "compress-pdf":
            return [
                OptionField("level", "Strength", .choice([
                    .init("light", "Light"),
                    .init("medium", "Medium"),
                    .init("strong", "Strong"),
                ])),
                OptionField("fitUnder", "Fit under", .sizeTarget(SizeTargets.pdf)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "merge-pdfs":
            return [
                OptionField("bookmarks", "Add a bookmark for each file", .toggle),
                OptionField("imagePageSize", "Image pages", .choice(pageSizes)),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "split-pdf":
            return [
                OptionField("mode", "Split into", .choice([
                    .init("each", "One file per page"),
                    .init("ranges", "Page ranges"),
                    .init("every", "Every few pages"),
                ])),
                OptionField("ranges", "Pages", .text(placeholder: "e.g. 1-3, 7 (one file each)", optional: false),
                            visibleWhen: .init("mode", in: ["ranges"])),
                OptionField("every", "Pages per file", .integer(range: 1...1000, unit: nil, optional: false),
                            visibleWhen: .init("mode", in: ["every"])),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "organize-pages":
            return [
                OptionField("order", "Page order", .text(placeholder: "all, or e.g. 3, 1-2", optional: false)),
                OptionField("delete", "Delete pages", .text(placeholder: "e.g. 1-3, 7", optional: false)),
                OptionField("rotate", "Rotate pages", .text(placeholder: "e.g. 1:90, 3:180", optional: false),
                            help: "Page, then degrees clockwise."),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "images-to-pdf":
            return [
                OptionField("pageSize", "Page size", .choice(pageSizes)),
                OptionField("margin", "Margin", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false),
                            visibleWhen: .init("pageSize", in: ["a4", "letter"])),
                OptionField("order", "Order", .choice([
                    .init("given", "As added"),
                    .init("name", "By name"),
                    .init("date", "By date"),
                ])),
                OptionField("compressImages", "Make the PDF smaller", .toggle),
                OptionField("quality", "Image quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("compressImages", in: ["true"])),
                OptionField("maxPixelSize", "Image size at most", .integer(range: 600...10000, unit: "px", optional: false),
                            advanced: true, visibleWhen: .init("compressImages", in: ["true"])),
                OptionField("outputName", "File name", .text(placeholder: "Images", optional: false), advanced: true),
            ]
        case "pdf-to-images":
            return [
                OptionField("format", "Save as", .choice([
                    .init("jpeg", "JPG"),
                    .init("png", "PNG"),
                    .init("heic", "HEIC"),
                ])),
                OptionField("dpi", "Resolution", .integer(range: 36...600, unit: "DPI (150 = screen, 300 = print)", optional: false)),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true, visibleWhen: .init("format", in: ["jpeg", "heic"])),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "sign-pdf":
            return [
                OptionField("signatureImagePath", "Signature", .file(allowedExtensions: ["png", "jpg", "jpeg", "heic", "pdf"]),
                            help: "A picture of your signature; PNG with a transparent background looks best."),
                OptionField("page", "Page", .text(placeholder: "last, or a page number", optional: false)),
                OptionField("x", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right")),
                OptionField("y", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom")),
                OptionField("width", "Size", .slider(range: 0.05...1, step: 0.01, lowLabel: "Small", highLabel: "Large")),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "pdf-password":
            return [
                OptionField("action", "Action", .choice([
                    .init("add", "Add a password"),
                    .init("remove", "Remove the password"),
                ])),
                OptionField("password", "Password", .secret(placeholder: "Password")),
                OptionField("ownerPassword", "Separate password for editing", .secret(placeholder: "Optional"),
                            help: "Leave empty to use the same password.", advanced: true,
                            visibleWhen: .init("action", in: ["add"])),
            ]
        case "make-searchable":
            return [
                OptionField("skipPagesWithText", "Skip pages that already have text", .toggle),
                OptionField("languages", "Languages", .text(placeholder: "Automatic, or e.g. en-US, de-DE", optional: false),
                            advanced: true),
                OptionField("dpi", "Reading resolution", .integer(range: 150...600, unit: "DPI", optional: false),
                            help: "Higher reads small print better but takes longer.", advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]

        // MARK: PDF, launch batch D
        case "redact-pdf":
            return [
                OptionField("mode", "Redact", .choice([
                    .init("text", "Words and details"),
                    .init("pages", "Whole pages"),
                    .init("area", "An area"),
                ]), help: "Redacted pages become images, so nothing under the black boxes can be recovered."),
                OptionField("terms", "Words to remove", .text(placeholder: "e.g. Jane Smith, 4521 (commas between)", optional: false),
                            visibleWhen: .init("mode", in: ["text"])),
                OptionField("emails", "Email addresses", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("phoneNumbers", "Phone numbers", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("cardNumbers", "Card numbers", .toggle, visibleWhen: .init("mode", in: ["text"])),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("areaX", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaY", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaWidth", "Width", .slider(range: 0.01...1, step: 0.01, lowLabel: "Narrow", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaHeight", "Height", .slider(range: 0.01...1, step: 0.01, lowLabel: "Short", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("matchCase", "Match upper and lower case", .toggle, advanced: true,
                            visibleWhen: .init("mode", in: ["text"])),
                OptionField("wholeWords", "Whole words only", .toggle, help: "So “Ann” doesn't also remove part of “Annual”.",
                            advanced: true, visibleWhen: .init("mode", in: ["text"])),
                OptionField("dpi", "Resolution of redacted pages", .integer(range: 150...400, unit: "DPI", optional: false),
                            advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "fill-flatten-forms":
            return [
                OptionField("values", "Answers", .text(placeholder: "e.g. Name = Jane Doe; Agree = yes", optional: false),
                            help: "Optional. Use the field names exactly; the result lists them. Checkboxes take yes or no."),
                OptionField("flatten", "Lock the answers in (flatten)", .toggle,
                            help: "Burns fields and comments into the page so they can't be changed. Off keeps the form editable."),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "add-page-numbers":
            return [
                OptionField("position", "Position", .choice([
                    .init("bottom-center", "Bottom centre"),
                    .init("bottom-right", "Bottom right"),
                    .init("bottom-left", "Bottom left"),
                    .init("top-center", "Top centre"),
                    .init("top-right", "Top right"),
                    .init("top-left", "Top left"),
                ])),
                OptionField("format", "Style", .choice([
                    .init("n", "1"),
                    .init("page-n", "Page 1"),
                    .init("page-n-of-total", "Page 1 of N"),
                    .init("n-of-total", "1 / N"),
                ])),
                OptionField("startAt", "First page number", .integer(range: 0...9999, unit: nil, optional: false)),
                OptionField("skipFirstPage", "Leave the first page unnumbered", .toggle,
                            help: "The cover still counts. Set the first page number to 0 to number the next page 1."),
                OptionField("fontSize", "Text size", .integer(range: 6...36, unit: "pt", optional: false), advanced: true),
                OptionField("margin", "Distance from the edge", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false),
                            advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "crop-pdf":
            return [
                OptionField("mode", "Crop", .choice([
                    .init("auto", "Trim white margins"),
                    .init("margins", "By a set amount"),
                ])),
                OptionField("padding", "Leave around the content", .integer(range: 0...72, unit: "pt", optional: false),
                            visibleWhen: .init("mode", in: ["auto"])),
                OptionField("unit", "Measure in", .choice([
                    .init("points", "Points (72 = 1 inch)"),
                    .init("percent", "Percent of the page"),
                ]), visibleWhen: .init("mode", in: ["margins"])),
                OptionField("top", "Top", .integer(range: 0...1000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["margins"])),
                OptionField("bottom", "Bottom", .integer(range: 0...1000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["margins"])),
                OptionField("left", "Left", .integer(range: 0...1000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["margins"])),
                OptionField("right", "Right", .integer(range: 0...1000, unit: nil, optional: false), visibleWhen: .init("mode", in: ["margins"])),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "grayscale-pdf":
            return [
                OptionField("method", "Method", .choice([
                    .init("auto", "Keep text sharp"),
                    .init("images", "Pages as images"),
                ]), help: "Pages as images suits scans and is often smaller, but the text can't be selected."),
                OptionField("dpi", "Image resolution", .integer(range: 100...600, unit: "DPI", optional: false), advanced: true),
                OptionField("quality", "Image quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "web-to-pdf":
            return [
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                    .init("single", "One long page"),
                ]), help: "Takes .webloc and .url links and saved .html pages. Drag an address from Safari to make a link file."),
                OptionField("margin", "Margin", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false),
                            visibleWhen: .init("pageSize", in: ["a4", "letter"])),
                OptionField("width", "Browser width", .integer(range: 320...1920, unit: "px", optional: false),
                            help: "Narrow widths give the phone layout.", advanced: true),
                OptionField("timeout", "Give up after", .integer(range: 5...300, unit: "seconds", optional: false), advanced: true),
            ]
        case "web-clipper":
            return [
                OptionField("format", "Save as", .choice([
                    .init("pdf", "PDF"),
                    .init("markdown", "Markdown"),
                    .init("image", "Image"),
                    .init("fullPage", "Whole page image"),
                ]), help: "PDF, Markdown and Image keep just the article, without menus, ads and sidebars. Whole page image is a picture of the page as it looks."),
                OptionField("keepImages", "Keep pictures", .toggle,
                            help: "Markdown links to pictures where they are online.",
                            visibleWhen: .init("format", in: ["pdf", "markdown", "image"])),
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                    .init("single", "One long page"),
                ]), visibleWhen: .init("format", in: ["pdf"])),
                OptionField("timeout", "Give up after", .integer(range: 5...300, unit: "seconds", optional: false), advanced: true),
            ]
        case "extract-pdf-images":
            return [
                OptionField("minSize", "Skip images smaller than", .integer(range: 1...4000, unit: "px", optional: false),
                            help: "Leaves out icons, lines and spacers."),
                OptionField("format", "Save as", .choice([
                    .init("original", "Original (JPG stays JPG)"),
                    .init("png", "PNG"),
                ])),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        // MARK: PDF, scanning and printing
        case "scan-document":
            return [
                OptionField("look", "Look", .choice([
                    .init("colour", "Colour, white paper"),
                    .init("grey", "Grey"),
                    .init("bw", "Black and white"),
                    .init("original", "As photographed"),
                ]), help: "Add photos of paper, or use Import from iPhone to take them with your iPhone's camera."),
                OptionField("squareUp", "Find the paper and square it up", .toggle,
                            help: "A darker background behind the paper helps."),
                OptionField("searchable", "Make the text searchable", .toggle, help: "Text is recognised on this Mac."),
                OptionField("pageSize", "Page size", .choice([
                    .init("auto", "Automatic"),
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                    .init("fit", "Shape of the paper"),
                ])),
                OptionField("separate", "A PDF for each photo", .toggle, advanced: true),
                OptionField("quality", "Image quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true),
                OptionField("languages", "Languages", .text(placeholder: "Automatic, or e.g. en-US, de-DE", optional: false),
                            advanced: true, visibleWhen: .init("searchable", in: ["true"])),
                OptionField("outputName", "File name", .text(placeholder: "Scan", optional: false), advanced: true),
            ]
        case "clean-up-scans":
            return [
                OptionField("look", "Look", .choice([
                    .init("colour", "Colour"),
                    .init("grey", "Grey"),
                    .init("bw", "Black and white"),
                ]), help: "Pages without colour are stored grey either way, which keeps them small."),
                OptionField("straighten", "Straighten tilted pages", .toggle),
                OptionField("whiten", "White background, no shadows", .toggle),
                OptionField("removeSpecks", "Remove specks", .toggle),
                OptionField("removeBlankPages", "Remove blank pages", .toggle),
                OptionField("searchable", "Make the text searchable", .toggle,
                            help: "Pages that already had text keep it either way.", advanced: true),
                OptionField("quality", "Image quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "combine-odd-even":
            return [
                OptionField("reverseBacks", "Backs are last page first", .toggle,
                            help: "Add the fronts PDF first, then the backs. Or one PDF with the fronts followed by the backs."),
                OptionField("removeBlankBacks", "Leave out blank backs", .toggle),
                OptionField("outputName", "File name", .text(placeholder: "Combined", optional: false), advanced: true),
            ]
        case "change-page-size":
            return [
                OptionField("size", "New size", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                    .init("a3", "A3"),
                    .init("a5", "A5"),
                    .init("legal", "Legal"),
                    .init("tabloid", "Tabloid"),
                    .init("custom", "Custom"),
                ])),
                OptionField("customSize", "Custom size", .text(placeholder: "e.g. 210 x 297 mm or 8.5 x 11 in", optional: false),
                            visibleWhen: .init("size", in: ["custom"])),
                OptionField("scaling", "Content", .choice([
                    .init("fit", "Scale to fit"),
                    .init("fill", "Scale to fill (cuts edges)"),
                    .init("actual", "Keep its size"),
                ])),
                OptionField("orientation", "Orientation", .choice([
                    .init("auto", "Same as each page"),
                    .init("portrait", "Portrait"),
                    .init("landscape", "Landscape"),
                ]), advanced: true),
                OptionField("margin", "Margin", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false), advanced: true),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "pdf-booklet":
            return [
                OptionField("layout", "Layout", .choice([
                    .init("booklet", "Booklet"),
                    .init("2", "2 per sheet"),
                    .init("4", "4 per sheet"),
                    .init("6", "6 per sheet"),
                    .init("9", "9 per sheet"),
                ]), help: "Print a booklet double-sided, flipping on the short edge, then fold the stack in half."),
                OptionField("sheet", "Sheet", .choice([
                    .init("same", "Same as the pages"),
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                    .init("a3", "A3"),
                    .init("tabloid", "Tabloid"),
                ])),
                OptionField("order", "Order", .choice([
                    .init("across", "Across, then down"),
                    .init("down", "Down, then across"),
                ]), visibleWhen: .init("layout", in: ["2", "4", "6", "9"])),
                OptionField("binding", "Binding", .choice([
                    .init("left", "On the left"),
                    .init("right", "On the right (right-to-left languages)"),
                ]), advanced: true, visibleWhen: .init("layout", in: ["booklet"])),
                OptionField("borders", "Line round each page", .toggle),
                OptionField("margin", "Sheet margin", .integer(range: 0...144, unit: "pt (72 = 1 inch)", optional: false), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "batch-print":
            return [
                OptionField("copies", "Copies", .integer(range: 1...99, unit: nil, optional: false),
                            help: "The print dialog opens once when you press Print; its choices apply to every file."),
                OptionField("twoSided", "Two-sided", .choice([
                    .init("off", "Off"),
                    .init("long", "Long edge (like a book)"),
                    .init("short", "Short edge (like a notepad)"),
                ])),
                OptionField("fitToPaper", "Fit to the paper", .toggle),
                OptionField("paper", "Paper", .choice([
                    .init("auto", "The printer's paper"),
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ]), advanced: true),
                OptionField("printer", "Printer", .text(placeholder: "Default printer", optional: false), advanced: true),
            ]
        // Next 50: week 4
        case "pdf-to-excel":
            return [
                OptionField("format", "Save as", .choice([
                    .init("xlsx", "Excel (.xlsx)"),
                    .init("csv", "CSV"),
                ])),
                OptionField("layout", "Sheets", .choice([
                    .init("tables", "A sheet for each table"),
                    .init("combined", "All tables in one sheet"),
                    .init("pages", "Each page, every line"),
                ]), help: "One sheet suits statements whose table runs over many pages: the repeated header row is kept once."),
                OptionField("readScans", "Read scanned pages", .toggle, help: "Pages that are pictures of text are read on this Mac."),
                OptionField("cleanNumbers", "Make amounts real numbers", .toggle,
                            help: "1,234.50 and (12.00) become numbers you can add up."),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "pdf-to-powerpoint":
            return [
                OptionField("editableText", "Editable text", .toggle,
                            help: "Off: each slide is a picture of the page and looks exactly like it. On: the text goes in text boxes you can change."),
                OptionField("resolution", "Picture quality", .integer(range: 72...300, unit: "DPI", optional: false),
                            help: "Higher is sharper on big screens; lower makes a smaller file."),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "pdf-to-epub":
            return [
                OptionField("includePictures", "Include pictures", .toggle),
                OptionField("minPictureSize", "Skip pictures smaller than", .integer(range: 1...4000, unit: "px", optional: false),
                            visibleWhen: .init("includePictures", in: ["true"])),
                OptionField("title", "Title", .text(placeholder: "The PDF's own title", optional: false)),
                OptionField("author", "Author", .text(placeholder: "The PDF's own author", optional: false)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]

        // Next 50: week 1
        case "pdf-to-word":
            return [
                OptionField("pictures", "Keep pictures", .toggle),
                OptionField("tables", "Rebuild tables", .toggle,
                            help: "Text that lines up in columns becomes a Word table."),
                OptionField("keepPageBreaks", "Start a new page where the PDF does", .toggle,
                            help: "Off lets the text flow, which is easier to edit."),
                OptionField("ocr", "Read scanned pages", .toggle,
                            help: "Pages that are pictures of text are read with Live Text, on this Mac."),
                OptionField("pages", "Pages", .text(placeholder: "all, or e.g. 1-3, 7", optional: false), advanced: true),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "powerpoint-to-pdf":
            return [
                OptionField("layout", "Layout", .choice([
                    .init("slides", "Slides"),
                    .init("notes", "Slides with notes"),
                    .init("handouts", "Handouts"),
                ]), help: "Keynote opens each PowerPoint file and exports it, so it must be installed (free from the App Store). macOS asks once for permission to control it."),
                OptionField("includeSkipped", "Include skipped slides", .toggle),
                OptionField("imageQuality", "Picture quality", .choice([
                    .init("best", "Best"),
                    .init("better", "Better"),
                    .init("good", "Good (smaller)"),
                ]), advanced: true),
            ]
        case "excel-to-pdf":
            return [
                OptionField("engine", "Lay out with", .choice([
                    .init("auto", "Numbers if installed"),
                    .init("numbers", "Numbers"),
                    .init("table", "FileCaddy (CSV and .xlsx)"),
                ]), help: "Numbers keeps Excel's look (free from the App Store; macOS asks once for permission to control it). FileCaddy draws a plain table of the values, with no other app needed."),
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ]), visibleWhen: .init("engine", in: ["auto", "table"])),
                OptionField("orientation", "Orientation", .choice([
                    .init("auto", "Automatic"),
                    .init("portrait", "Portrait"),
                    .init("landscape", "Landscape"),
                ]), help: "Automatic turns wide tables sideways.", visibleWhen: .init("engine", in: ["auto", "table"])),
                OptionField("fontSize", "Text size", .integer(range: 6...24, unit: "pt", optional: false), advanced: true,
                            visibleWhen: .init("engine", in: ["auto", "table"])),
            ]
        // MARK: Files (launch batch E)
        case "batch-rename":
            return [
                OptionField("template", "New name", .text(placeholder: "{name}, e.g. Trip {n:3} or {date}-{name}", optional: false),
                            help: "{name} current name, {n} number, {n:3} 001, {date} date taken or file date, {folder} folder name. The extension is kept."),
                OptionField("find", "Find", .text(placeholder: "Text to find (optional)", optional: false)),
                OptionField("replace", "Replace with", .text(placeholder: "Leave empty to delete it", optional: false)),
                OptionField("caseStyle", "Letters", .choice([
                    .init("unchanged", "Keep as is"),
                    .init("lower", "lowercase"),
                    .init("upper", "UPPERCASE"),
                    .init("title", "Title Case"),
                    .init("kebab", "words-with-dashes"),
                    .init("snake", "words_with_underscores"),
                ])),
                OptionField("sortBy", "Number in order of", .choice([
                    .init("name", "Name"),
                    .init("date", "Date"),
                    .init("given", "As added"),
                ])),
                OptionField("previewOnly", "Preview only (rename nothing)", .toggle,
                            help: "Renaming changes the original files' names. Preview lists every new name first."),
                OptionField("startNumber", "First number", .integer(range: 0...1_000_000, unit: nil, optional: false), advanced: true),
                OptionField("numberStep", "Count up by", .integer(range: 1...1000, unit: nil, optional: false), advanced: true),
                OptionField("useRegex", "Find is a regular expression", .toggle, advanced: true),
                OptionField("matchCase", "Match upper and lower case", .toggle, advanced: true),
                OptionField("lowercaseExtension", "Lowercase extensions (.JPG to .jpg)", .toggle, advanced: true),
            ]
        case "file-checksums":
            return [
                OptionField("sha256", "SHA-256", .toggle),
                OptionField("sha1", "SHA-1", .toggle),
                OptionField("md5", "MD5", .toggle),
                OptionField("compareWith", "Compare with", .text(placeholder: "Paste the expected checksum (optional)", optional: false),
                            help: "From the download page. A whole checksum file works too; each file is matched by name."),
                OptionField("saveChecksumFile", "Save a checksum file", .toggle,
                            help: "name.ext.sha256, which Terminal's shasum -c can check later."),
            ]
        case "split-join-files":
            return [
                OptionField("mode", "Action", .choice([
                    .init("auto", "Automatic"),
                    .init("split", "Split"),
                    .init("join", "Join parts"),
                ]), help: "Automatic joins numbered parts (.001, .002…) and splits everything else."),
                OptionField("partSize", "Parts up to", .choice([
                    .init("10mb", "10 MB"),
                    .init("25mb", "25 MB"),
                    .init("100mb", "100 MB"),
                    .init("custom", "Custom"),
                ]), visibleWhen: .init("mode", in: ["auto", "split"])),
                OptionField("customSizeMB", "Custom size", .integer(range: 1...100_000, unit: "MB", optional: false),
                            visibleWhen: .init("partSize", in: ["custom"])),
                OptionField("writeChecksum", "Save a checksum file for checking the join", .toggle, advanced: true,
                            visibleWhen: .init("mode", in: ["auto", "split"])),
            ]
        case "fix-file-dates":
            return [
                OptionField("source", "Use", .choice([
                    .init("auto", "Date taken, else name"),
                    .init("taken", "Date taken"),
                    .init("fileName", "Date in the name"),
                    .init("chosen", "A date I choose"),
                ]), help: "Date taken comes from photos' EXIF and videos' metadata. Names like IMG_20240512_143015 or WhatsApp Image 2024-05-12 at 14.30.15 work."),
                OptionField("chosenDate", "Date", .text(placeholder: "e.g. 2024-05-12 14:30", optional: false),
                            visibleWhen: .init("source", in: ["chosen"])),
                OptionField("setCreated", "Set the created date", .toggle),
                OptionField("setModified", "Set the modified date", .toggle),
                OptionField("previewOnly", "Preview only (change nothing)", .toggle,
                            help: "This tool changes the dates on the original files. Preview lists old and new dates first."),
                OptionField("addDateToPhotos", "Also save a copy of photos with the date taken inside", .toggle,
                            help: "For photos with no date taken. The original image isn't rewritten.", advanced: true),
            ]
        case "organize-files":
            return [
                OptionField("organizeBy", "Sort into folders by", .choice([
                    .init("kind", "Kind"),
                    .init("date", "Date"),
                    .init("extension", "Extension"),
                ]), help: "Kind: Images, Videos, Documents, Audio, Archives, Other. Date: when a photo was taken, else the file's date."),
                OptionField("dateFolders", "Folders", .choice([
                    .init("yearMonth", "2024 / 05"),
                    .init("yearMonthFlat", "2024-05"),
                    .init("year", "2024"),
                ]), visibleWhen: .init("organizeBy", in: ["date"])),
                OptionField("previewOnly", "Preview only (move nothing)", .toggle,
                            help: "This tool moves the original files into new folders next to them. Nothing is overwritten."),
            ]
        case "merge-csv":
            return [
                OptionField("matchHeaders", "Match columns", .choice([
                    .init("loose", "By similar name"),
                    .init("exact", "By exact name"),
                ]), help: "Similar ignores case, spaces and punctuation, so First Name and first_name line up."),
                OptionField("addSourceColumn", "Add a column with each row's file name", .toggle),
                OptionField("sourceColumnName", "Column name", .text(placeholder: "Source file", optional: false),
                            visibleWhen: .init("addSourceColumn", in: ["true"])),
                OptionField("outputDelimiter", "Save with", .choice([
                    .init("comma", "Commas"),
                    .init("semicolon", "Semicolons"),
                    .init("tab", "Tabs (.tsv)"),
                ])),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
                OptionField("delimiter", "Files use", .choice([
                    .init("auto", "Detect"),
                    .init("comma", "Commas"),
                    .init("semicolon", "Semicolons"),
                    .init("tab", "Tabs"),
                ]), advanced: true),
            ]
        case "convert-documents":
            return [
                OptionField("format", "Save as", .choice([
                    .init("pdf", "PDF"),
                    .init("docx", "Word (.docx)"),
                    .init("doc", "Word 97–2004 (.doc)"),
                    .init("rtf", "RTF"),
                    .init("odt", "OpenDocument (.odt)"),
                    .init("html", "Web page (.html)"),
                    .init("txt", "Plain text"),
                    .init("md", "Markdown"),
                ]), help: "Takes Word (.docx and old .doc), RTF, OpenDocument, HTML, text and Markdown files. Files already in this format are skipped."),
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ]), visibleWhen: .init("format", in: ["pdf"])),
            ]
        case "markdown-to-pdf":
            return [
                OptionField("format", "Save as", .choice([
                    .init("pdf", "PDF"),
                    .init("docx", "Word (.docx)"),
                    .init("html", "Web page (.html)"),
                ])),
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ]), visibleWhen: .init("format", in: ["pdf"])),
                OptionField("style", "Style", .choice([
                    .init("sans", "Clean"),
                    .init("serif", "Book"),
                ]), visibleWhen: .init("format", in: ["pdf", "html"])),
                OptionField("pageNumbers", "Page numbers", .toggle, visibleWhen: .init("format", in: ["pdf"])),
                OptionField("loadWebImages", "Load pictures from the web", .toggle,
                            help: "Off: pictures stored online are left out and nothing goes online.", advanced: true),
            ]
        case "convert-to-markdown":
            return [
                OptionField("keepLinks", "Keep links", .toggle),
                OptionField("keepImages", "Keep picture links", .toggle,
                            help: "Web pages only. Markdown is text, so pictures in Word files and PDFs are left out."),
            ]
        case "compress-office":
            return [
                OptionField("maxSize", "Pictures at most", .integer(range: 0...8000, unit: "px on the longest side (0 = keep)", optional: false),
                            help: "Slides fill a screen at 1920 px."),
                OptionField("quality", "Quality", .slider(range: 0.3...0.95, step: 0.05, lowLabel: "Smaller", highLabel: "Better")),
                OptionField("convertPNG", "Save screenshots as JPEG", .toggle,
                            help: "Only pictures with no see-through parts, and only when it at least halves them.", advanced: true),
            ]
        case "convert-iwork":
            return [
                OptionField("format", "Save as", .choice([
                    .init("office", "Word, Excel & PowerPoint"),
                    .init("pdf", "PDF"),
                ]), help: "Pages, Numbers or Keynote does the export, so it must be installed. macOS asks once for permission to control it."),
            ]
        case "epub-to-pdf":
            return [
                OptionField("pageSize", "Pages", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ])),
                OptionField("textSize", "Text size", .choice([
                    .init("small", "Small"),
                    .init("medium", "Medium"),
                    .init("large", "Large"),
                ])),
                OptionField("pageNumbers", "Page numbers", .toggle),
            ]
        // Batch: data
        case "convert-spreadsheets":
            return [
                OptionField("format", "Convert to", .choice([
                    .init("xlsx", "Excel (.xlsx)"),
                    .init("csv", "CSV"),
                    .init("tsv", "Tab separated (.tsv)"),
                    .init("json", "JSON"),
                ])),
                OptionField("sheets", "From a workbook", .choice([
                    .init("all", "Every sheet"),
                    .init("first", "First sheet only"),
                ]), help: "As CSV, each sheet becomes its own file."),
                OptionField("excelFriendly", "Save so Excel shows accents correctly", .toggle,
                            help: "Adds a UTF-8 marker at the start. Turn off for code that doesn't expect it.",
                            visibleWhen: .init("format", in: ["csv", "tsv"])),
                OptionField("delimiter", "Separate values with", .choice([
                    .init("comma", "Commas"),
                    .init("semicolon", "Semicolons"),
                ]), help: "Semicolons suit Excel set up for European number formats.",
                            visibleWhen: .init("format", in: ["csv"])),
                OptionField("numbersAsNumbers", "Store numbers as numbers", .toggle,
                            help: "So Excel can add them up. Codes with leading zeros, like 007, stay as text.",
                            visibleWhen: .init("format", in: ["xlsx"])),
                OptionField("headerRow", "First row is a header", .toggle,
                            help: "Bold and frozen in Excel; the names of each field in JSON.", advanced: true),
            ]
        case "split-csv":
            return [
                OptionField("splitBy", "Split by", .choice([
                    .init("rows", "Rows per file"),
                    .init("files", "Number of files"),
                    .init("size", "File size"),
                    .init("column", "Values in a column"),
                ])),
                OptionField("rowsPerFile", "Rows per file", .integer(range: 1...10_000_000, unit: "rows", optional: false),
                            visibleWhen: .init("splitBy", in: ["rows"])),
                OptionField("fileCount", "Number of files", .integer(range: 2...1000, unit: "files", optional: false),
                            visibleWhen: .init("splitBy", in: ["files"])),
                OptionField("maxSizeMB", "Largest file", .integer(range: 1...10_000, unit: "MB", optional: false),
                            visibleWhen: .init("splitBy", in: ["size"])),
                OptionField("column", "Column", .text(placeholder: "Name from the first row, or 1, 2, 3…", optional: false),
                            help: "Each different value gets its own file, such as one per country.",
                            visibleWhen: .init("splitBy", in: ["column"])),
                OptionField("keepHeader", "Repeat the header row in every file", .toggle),
            ]
        case "clean-up-csv":
            return [
                OptionField("trimSpaces", "Trim spaces around values", .toggle),
                OptionField("removeEmptyRows", "Remove empty rows", .toggle),
                OptionField("removeDuplicates", "Remove repeated rows", .toggle,
                            help: "Keeps the first of rows that match exactly."),
                OptionField("fixEncoding", "Fix garbled text", .toggle,
                            help: "Repairs text like CafÃ© that was saved in the wrong encoding."),
                OptionField("dates", "Dates", .choice([
                    .init("keep", "Leave as they are"),
                    .init("iso", "Year-month-day (2024-03-31)"),
                ])),
                OptionField("dateOrder", "Dates like 03/04/2024 are", .choice([
                    .init("auto", "Work it out"),
                    .init("dayFirst", "Day first (UK)"),
                    .init("monthFirst", "Month first (US)"),
                ]), visibleWhen: .init("dates", in: ["iso"])),
                OptionField("removeEmptyColumns", "Remove empty columns", .toggle, advanced: true),
                OptionField("headerRow", "First row is a header", .toggle, advanced: true),
                OptionField("delimiter", "Separate values with", .choice([
                    .init("keep", "Same as now"),
                    .init("comma", "Commas"),
                    .init("semicolon", "Semicolons"),
                    .init("tab", "Tabs (.tsv)"),
                ]), advanced: true),
                OptionField("lineEndings", "Line endings", .choice([
                    .init("crlf", "Windows and Excel (CRLF)"),
                    .init("lf", "Mac and Linux (LF)"),
                ]), advanced: true),
                OptionField("encoding", "Save as", .choice([
                    .init("utf8bom", "UTF-8 for Excel"),
                    .init("utf8", "Plain UTF-8"),
                ]), advanced: true),
            ]
        case "convert-data-formats":
            return [
                OptionField("format", "Convert to", .choice([
                    .init("yaml", "YAML"),
                    .init("json", "JSON"),
                    .init("xml", "XML"),
                    .init("plist", "Property list"),
                    .init("csv", "CSV"),
                ])),
                OptionField("prettyPrint", "Indent so it's readable", .toggle,
                            visibleWhen: .init("format", in: ["json"])),
                OptionField("plistFormat", "Property list", .choice([
                    .init("xml", "Readable (XML)"),
                    .init("binary", "Binary (smaller)"),
                ]), visibleWhen: .init("format", in: ["plist"])),
                OptionField("rootName", "Outer element", .text(placeholder: "root", optional: false),
                            help: "Used when the data doesn't have a single top-level key.",
                            visibleWhen: .init("format", in: ["xml"])),
                OptionField("sortKeys", "Sort keys A to Z", .toggle),
                OptionField("detectTypes", "From CSV, turn 12 into a number and true into true", .toggle,
                            help: "Off keeps every value as text.", advanced: true),
            ]
        case "convert-contacts":
            return [
                OptionField("action", "Do", .choice([
                    .init("auto", "Convert (vCard ⇄ CSV)"),
                    .init("toCSV", "Make a CSV"),
                    .init("toVCard", "Make a vCard"),
                    .init("split", "One card per file"),
                    .init("merge", "Merge into one .vcf"),
                ])),
                OptionField("csvLayout", "CSV for", .choice([
                    .init("google", "Google Contacts"),
                    .init("outlook", "Outlook"),
                ]), visibleWhen: .init("action", in: ["auto", "toCSV"])),
                OptionField("vcardVersion", "vCard version", .choice([
                    .init("3.0", "3.0 (works everywhere)"),
                    .init("4.0", "4.0"),
                ]), help: "For cards made from CSV. Cards from .vcf files are kept as they are.", advanced: true),
                OptionField("removeDuplicates", "Leave out repeated contacts", .toggle,
                            help: "Same name and first email or phone number."),
            ]
        case "json-formatter":
            return [
                OptionField("action", "Do", .choice([
                    .init("pretty", "Pretty-print"),
                    .init("minify", "Minify"),
                    .init("check", "Check only"),
                ])),
                OptionField("indent", "Indent with", .choice([
                    .init("2", "2 spaces"),
                    .init("4", "4 spaces"),
                    .init("tab", "Tabs"),
                ]), visibleWhen: .init("action", in: ["pretty"])),
                OptionField("sortKeys", "Sort keys A to Z", .toggle,
                            visibleWhen: .init("action", in: ["pretty", "minify"])),
            ]
        case "zip-unzip":
            let packing = OptionField.Condition("mode", in: ["auto", "zip"])
            return [
                OptionField("mode", "Action", .choice([
                    .init("auto", "Automatic"),
                    .init("zip", "Zip"),
                    .init("unzip", "Unzip"),
                ]), help: "Automatic unzips archives (ZIP, 7z, RAR, tar, gz) and zips everything else into one archive."),
                OptionField("format", "Format", .choice([
                    .init("zip", "ZIP"),
                    .init("7z", "7z"),
                ]), help: "ZIP opens on any computer. 7z is often smaller but needs an app such as The Unarchiver.",
                            visibleWhen: packing),
                OptionField("password", "Password", .secret(placeholder: "Optional"),
                            help: "Locks a new ZIP, or opens a locked archive. Not saved. 7z files can't be locked here."),
                OptionField("encryption", "Lock with", .choice([
                    .init("aes256", "AES-256 (strong)"),
                    .init("zipcrypto", "ZipCrypto (opens in Windows' own unzip; weaker)"),
                ]), visibleWhen: .init("format", in: ["zip"])),
                OptionField("splitSize", "Split into parts", .choice([
                    .init("none", "No"),
                    .init("25mb", "25 MB"),
                    .init("100mb", "100 MB"),
                    .init("1gb", "1 GB"),
                    .init("custom", "Custom"),
                ]), help: "Parts end .001, .002… Drop the .001 part here to unzip them all.", visibleWhen: packing),
                OptionField("customSplitMB", "Part size", .integer(range: 1...100_000, unit: "MB", optional: false),
                            visibleWhen: .init("splitSize", in: ["custom"])),
                OptionField("archiveName", "Archive name", .text(placeholder: "Named after the files", optional: false),
                            advanced: true, visibleWhen: packing),
            ]
        case "find-duplicate-files":
            return [
                OptionField("previewOnly", "List only (move nothing to the Trash)", .toggle,
                            help: "Turn this off to move the extra copies to the Trash. One copy of each file always stays."),
                OptionField("keep", "Keep", .choice([
                    .init("oldest", "The oldest copy"),
                    .init("newest", "The newest copy"),
                    .init("shortestName", "The shortest name"),
                ])),
                OptionField("similarPhotos", "Also list photos that look alike", .toggle,
                            help: "Resized or re-saved copies and bursts. These are only listed, never moved."),
            ]

        // Next 50: week 2
        case "edit-pdf":
            let shapes = ["rectangle", "ellipse"]
            return [
                OptionField("add", "Add", .choice([
                    .init("text", "Text"),
                    .init("image", "Picture"),
                    .init("whiteout", "White-out"),
                    .init("highlight", "Highlight"),
                    .init("rectangle", "Box"),
                    .init("ellipse", "Oval"),
                    .init("line", "Line"),
                ])),
                OptionField("text", "Text", .text(placeholder: "What to write (new lines allowed)", optional: false),
                            visibleWhen: .init("add", in: ["text"])),
                OptionField("imagePath", "Picture", .file(allowedExtensions: ["png", "jpg", "jpeg", "heic", "tiff", "gif", "webp"]),
                            help: "A PNG with a transparent background looks best for logos and stamps.",
                            visibleWhen: .init("add", in: ["image"])),
                OptionField("pages", "Pages", .text(placeholder: "1, or e.g. 1-3, last, all", optional: false)),
                OptionField("x", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right")),
                OptionField("y", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom")),
                OptionField("width", "Width", .slider(range: 0.01...1, step: 0.01, lowLabel: "Narrow", highLabel: "Full"),
                            help: "Text wraps at this width; a picture is this wide."),
                OptionField("height", "Height", .slider(range: 0...1, step: 0.01, lowLabel: "Short", highLabel: "Full"),
                            help: "For text, the height of the box painted under it. For a line, 0 keeps it level.",
                            visibleWhen: .init("add", in: ["text", "whiteout", "highlight", "line"] + shapes)),
                OptionField("fontSize", "Text size", .integer(range: 4...200, unit: "pt", optional: false),
                            visibleWhen: .init("add", in: ["text"])),
                OptionField("font", "Font", .choice([
                    .init("sans", "Helvetica"),
                    .init("serif", "Times"),
                    .init("mono", "Courier"),
                ]), visibleWhen: .init("add", in: ["text"])),
                OptionField("bold", "Bold", .toggle, visibleWhen: .init("add", in: ["text"])),
                OptionField("color", "Colour", .color, visibleWhen: .init("add", in: ["text", "line"] + shapes)),
                OptionField("coverFirst", "White out what's under the text first", .toggle,
                            help: "To correct a word: the old one is covered with the fill colour, then the new one written on top.",
                            visibleWhen: .init("add", in: ["text"])),
                OptionField("fillColor", "Fill colour", .color, visibleWhen: .init("add", in: ["text", "whiteout", "highlight"] + shapes)),
                OptionField("filled", "Fill the shape", .toggle, visibleWhen: .init("add", in: shapes)),
                OptionField("lineWidth", "Line width", .slider(range: 0.5...12, step: 0.5, lowLabel: "Thin", highLabel: "Thick"),
                            visibleWhen: .init("add", in: ["line"] + shapes)),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "vocal-remover":
            return [
                OptionField("output", "Save", .choice([
                    .init("instrumental", "Instrumental"),
                    .init("vocals", "Vocals only"),
                    .init("both", "Both"),
                ]), help: "Instrumental is the song without the singing, for karaoke. Both saves two files."),
                OptionField("method", "How", .choice([
                    .init("auto", "Automatic"),
                    .init("voiceIsolation", "Voice isolation"),
                    .init("centre", "Centre removal"),
                ]), help: "Automatic uses Apple's voice isolation where this Mac has it. Centre removal works on stereo songs only, and can't make vocals on their own."),
                OptionField("keepBass", "Keep the bass", .toggle,
                            help: "Kick drum and bass are mixed in the centre too; this keeps them.",
                            visibleWhen: .init("method", in: ["auto", "centre"])),
                OptionField("bassCutoff", "Keep the centre below", .integer(range: 40...400, unit: "Hz", optional: false),
                            advanced: true, visibleWhen: .init("keepBass", in: ["true"])),
            ]
        case "bpm-key-finder":
            return [
                OptionField("saveAs", "Save as", .choice([
                    .init("txt", "Report"),
                    .init("csv", "Spreadsheet (CSV)"),
                ])),
                OptionField("keyNotation", "Keys as", .choice([
                    .init("both", "C major (8B)"),
                    .init("standard", "C major"),
                    .init("camelot", "Camelot (8B)"),
                ]), help: "Camelot codes are what DJ software uses for mixing in key."),
                OptionField("writeBPMTag", "Also save MP3 and M4A copies with the BPM in their tags", .toggle,
                            help: "The originals aren't changed."),
                OptionField("listenSeconds", "Listen to", .integer(range: 0...3_600, unit: "s (0 = the whole song)", optional: false),
                            advanced: true),
                OptionField("outputName", "File name", .text(placeholder: "BPM and Key", optional: false), advanced: true),
            ]
        case "signature-maker":
            return [
                OptionField("ink", "Ink", .choice([
                    .init("black", "Black"),
                    .init("blue", "Blue"),
                    .init("keep", "Pen's own colour"),
                ])),
                OptionField("width", "Width", .integer(range: 0...4_000, unit: "px (0 = fit the ink)", optional: false),
                            help: "Forms often ask for 140 × 60 or 300 × 100 pixels."),
                OptionField("height", "Height", .integer(range: 0...4_000, unit: "px (0 = fit the ink)", optional: false)),
                OptionField("maxKB", "File size at most", .integer(range: 0...10_000, unit: "KB (0 = no limit)", optional: false)),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG (transparent)"),
                    .init("jpeg", "JPG (on white)"),
                ])),
                OptionField("strength", "Strength", .slider(range: 0...1, step: 0.05, lowLabel: "Less paper", highLabel: "Fainter strokes"),
                            help: "Raise it for pencil or a light pen; lower it if paper texture shows."),
                OptionField("removeSpecks", "Clear dust and specks", .toggle, advanced: true),
            ]
        case "colour-picker":
            return [
                OptionField("colours", "Colours", .integer(range: 1...16, unit: nil, optional: false),
                            help: "1 gives the picture's average colour."),
                OptionField("saveAs", "Save as", .choice([
                    .init("txt", "Report"),
                    .init("css", "CSS variables"),
                    .init("json", "JSON"),
                    .init("none", "Nothing (copy from the result)"),
                ])),
                OptionField("swatch", "Also save a swatch image", .toggle),
                OptionField("ignoreTransparent", "Leave out see-through pixels", .toggle, advanced: true),
            ]
        case "placeholder-maker":
            let withText = OptionField.Condition("text", in: ["paragraphs", "sentences", "words"])
            return [
                OptionField("text", "Text", .choice([
                    .init("paragraphs", "Paragraphs"),
                    .init("sentences", "Sentences"),
                    .init("words", "Words"),
                    .init("none", "No text"),
                ])),
                OptionField("count", "How many", .integer(range: 1...1_000, unit: nil, optional: false), visibleWhen: withText),
                OptionField("startWithLorem", "Start with “Lorem ipsum dolor sit amet”", .toggle, visibleWhen: withText),
                OptionField("textFormat", "Text as", .choice([
                    .init("txt", "Plain text"),
                    .init("docx", "Word"),
                    .init("rtf", "RTF"),
                    .init("html", "Web page"),
                ]), visibleWhen: withText),
                OptionField("imageSizes", "Image sizes", .text(placeholder: "e.g. 1200x630, 300x250", optional: false),
                            help: "A grey placeholder image for each size, labelled with it. Leave empty for text only."),
                OptionField("imageFormat", "Images as", .choice([
                    .init("png", "PNG"),
                    .init("jpeg", "JPG"),
                ])),
                OptionField("background", "Image colour", .color),
                OptionField("labelColour", "Label colour", .color),
                OptionField("label", "Write the size on each image", .toggle),
            ]
        case "timestamp-converter":
            return [
                OptionField("timeZone", "Time zone", .text(placeholder: "This Mac's (or UTC, Europe/London, +05:30)", optional: false),
                            help: "Dates are shown in this zone, and dates without a zone are read in it."),
                OptionField("unit", "Numbers are", .choice([
                    .init("auto", "Automatic (by digits)"),
                    .init("seconds", "Seconds"),
                    .init("milliseconds", "Milliseconds"),
                    .init("microseconds", "Microseconds"),
                    .init("nanoseconds", "Nanoseconds"),
                ])),
                OptionField("convertTo", "CSV: add a column of", .choice([
                    .init("auto", "Dates, or timestamps for dates"),
                    .init("iso", "ISO 8601"),
                    .init("isoUTC", "ISO 8601 in UTC"),
                    .init("readable", "Date and time in words"),
                    .init("rfc2822", "RFC 2822"),
                    .init("unixSeconds", "Unix seconds"),
                    .init("unixMilliseconds", "Unix milliseconds"),
                ])),
                OptionField("column", "CSV column", .text(placeholder: "Found automatically, or a name or number", optional: false),
                            advanced: true),
            ]

        // MARK: Next 50: week 3
        case "remove-video-background":
            return [
                OptionField("background", "Background", .choice([
                    .init("transparent", "See-through (HEVC with alpha)"),
                    .init("green", "Green screen"),
                    .init("blur", "Blurred"),
                    .init("white", "White"),
                    .init("picture", "A picture"),
                ]), help: "Finds people in every frame on this Mac. See-through videos are .mov files that Final Cut Pro, iMovie, Keynote and Safari show see-through."),
                OptionField("picture", "Background picture", .file(allowedExtensions: ["jpg", "jpeg", "png", "heic", "tiff", "webp"]),
                            visibleWhen: .init("background", in: ["picture"])),
                OptionField("quality", "Quality", .choice([
                    .init("fast", "Fast"),
                    .init("balanced", "Balanced"),
                    .init("accurate", "Finest edges"),
                ]), help: "Finest edges is slowest, and best for hair.", advanced: true),
                OptionField("steadiness", "Steady edges", .slider(range: 0...1, step: 0.05, lowLabel: "Off", highLabel: "Steadiest"),
                            help: "Smooths the cut-out edge from frame to frame so it doesn't flicker.", advanced: true),
            ]
        case "image-to-svg":
            return [
                OptionField("style", "Style", .choice([
                    .init("colour", "Colours"),
                    .init("lineart", "Black and white line art"),
                ])),
                OptionField("colours", "Colours", .integer(range: 2...32, unit: nil, optional: false),
                            help: "Flat colours in the SVG, background included. Logos need 2 to 6.",
                            visibleWhen: .init("style", in: ["colour"])),
                OptionField("detail", "Detail", .choice([
                    .init("low", "Smooth"),
                    .init("medium", "Balanced"),
                    .init("high", "Fine"),
                ]), help: "Fine follows every bump; Smooth gives simpler shapes and a smaller file."),
                OptionField("background", "Background", .choice([
                    .init("remove", "See-through"),
                    .init("keep", "Keep it"),
                ])),
                OptionField("smooth", "Smooth curves", .toggle, help: "Off draws straight lines only.", advanced: true),
            ]
        case "edit-gif":
            return [
                OptionField("crop", "Crop", .choice([
                    .init("none", "Don't crop"),
                    .init("trim", "Trim plain borders"),
                    .init("1:1", "Square 1:1"),
                    .init("16:9", "Widescreen 16:9"),
                    .init("9:16", "Vertical 9:16"),
                    .init("4:5", "Portrait 4:5"),
                    .init("4:3", "Classic 4:3"),
                ]), help: "Shapes are cut from the middle."),
                OptionField("maxWidth", "Width at most", .integer(range: 0...4_000, unit: "px", optional: false),
                            help: "0 keeps the size. Never made bigger."),
                OptionField("speed", "Speed", .slider(range: 0.25...4, step: 0.25, lowLabel: "Slower", highLabel: "Faster"),
                            help: "1 keeps the speed; 2 plays twice as fast."),
                OptionField("direction", "Play", .choice([
                    .init("forward", "Forward"),
                    .init("reverse", "Backwards"),
                    .init("boomerang", "Boomerang"),
                ])),
                OptionField("output", "Save as", .choice([
                    .init("gif", "GIF"),
                    .init("frames", "Every frame as PNG"),
                ]), help: "Animated WebP and PNG files are saved as GIFs."),
            ]
        case "icon-maker":
            return [
                OptionField("make", "Make", .choice([
                    .init("favicon", "Favicon set for a website"),
                    .init("windows", "Windows .ico"),
                    .init("mac", "Mac .icns"),
                    .init("ios", "iOS app icon"),
                    .init("all", "All of them"),
                    .init("png", "PNG from an .ico or .icns"),
                ]), help: "Start from a square picture of 512 px or more for the sharpest icons."),
                OptionField("shape", "Shape", .choice([
                    .init("fit", "Fit the whole picture"),
                    .init("crop", "Fill the square"),
                ]), help: "Fill crops a wide picture to its middle square.",
                            visibleWhen: .init("make", in: ["favicon", "windows", "mac", "ios", "all"])),
                OptionField("padding", "Space around", .integer(range: 0...30, unit: "%", optional: false),
                            visibleWhen: .init("make", in: ["favicon", "windows", "mac", "ios", "all"])),
                OptionField("background", "Background colour", .text(placeholder: "See-through (e.g. #FFFFFF)", optional: false),
                            help: "iOS icons can't be see-through, so they get white if this is empty.", advanced: true,
                            visibleWhen: .init("make", in: ["favicon", "windows", "mac", "ios", "all"])),
                OptionField("zip", "Zip the set", .toggle, help: "Sets come as a folder; this saves a .zip instead.",
                            visibleWhen: .init("make", in: ["favicon", "ios", "all"])),
            ]
        case "compare-documents":
            return [
                OptionField("compare", "Compare", .choice([
                    .init("words", "Word by word"),
                    .init("lines", "Line by line"),
                    .init("visual", "PDF pages as pictures"),
                ]), help: "Add the old version first, then the new one. Works on text, Markdown, Word, RTF and PDF files."),
                OptionField("output", "Report", .choice([
                    .init("html", "Web page"),
                    .init("pdf", "PDF"),
                ]), visibleWhen: .init("compare", in: ["words", "lines"])),
                OptionField("ignoreWhitespace", "Ignore spacing and line breaks", .toggle,
                            visibleWhen: .init("compare", in: ["words", "lines"])),
                OptionField("ignoreCase", "Ignore capitals", .toggle, advanced: true,
                            visibleWhen: .init("compare", in: ["words", "lines"])),
            ]
        case "clean-up-text":
            return [
                OptionField("textCase", "Capitals", .choice([
                    .init("keep", "Leave as they are"),
                    .init("upper", "UPPERCASE"),
                    .init("lower", "lowercase"),
                    .init("title", "Title Case"),
                    .init("sentence", "Sentence case"),
                    .init("camel", "camelCase"),
                    .init("snake", "snake_case"),
                    .init("kebab", "kebab-case"),
                ]), help: "camelCase, snake_case and kebab-case turn each line into one name."),
                OptionField("joinLines", "Join lines broken mid-sentence", .toggle,
                            help: "For text copied out of a PDF or an email. Paragraphs and lists stay apart."),
                OptionField("spaces", "Remove extra spaces", .toggle),
                OptionField("blankLines", "Blank lines", .choice([
                    .init("keep", "Keep"),
                    .init("collapse", "At most one"),
                    .init("remove", "Remove all"),
                ])),
                OptionField("sort", "Sort lines", .choice([
                    .init("none", "Don't sort"),
                    .init("az", "A to Z"),
                    .init("za", "Z to A"),
                ])),
                OptionField("removeDuplicates", "Remove repeated lines", .toggle),
                OptionField("quotes", "Quotes", .choice([
                    .init("keep", "Leave as they are"),
                    .init("straight", "Straight \" '"),
                    .init("smart", "Curly “ ’"),
                ]), advanced: true),
            ]

        // MARK: Next 50: week 7
        case "remove-object":
            return [
                OptionField("mode", "Remove", .choice([
                    .init("area", "An area I mark"),
                    .init("people", "People"),
                ]), help: "The gap is filled from the rest of the picture, on this Mac. Plain backgrounds like sky, grass or walls work best."),
                OptionField("areaX", "From the left", .slider(range: 0...1, step: 0.01, lowLabel: "Left", highLabel: "Right"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaY", "From the top", .slider(range: 0...1, step: 0.01, lowLabel: "Top", highLabel: "Bottom"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaWidth", "Width", .slider(range: 0.01...1, step: 0.01, lowLabel: "Narrow", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("areaHeight", "Height", .slider(range: 0.01...1, step: 0.01, lowLabel: "Short", highLabel: "Full"),
                            visibleWhen: .init("mode", in: ["area"])),
                OptionField("moreAreas", "More areas", .text(placeholder: "left, top, width, height in %; e.g. 70, 85, 25, 10", optional: false),
                            help: "Separate several areas with semicolons.", advanced: true, visibleWhen: .init("mode", in: ["area"])),
                OptionField("grow", "Grow the area by", .integer(range: 0...50, unit: "‰ of the shorter side", optional: false),
                            help: "Takes soft edges and shadows too.", advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "convert-fonts":
            return [
                OptionField("format", "Convert to", .choice([
                    .init("desktop", "TTF or OTF (to install)"),
                    .init("woff2", "WOFF2 (websites)"),
                    .init("woff", "WOFF (older browsers)"),
                    .init("ttf", "TTF only"),
                    .init("otf", "OTF only"),
                ]), help: "TrueType fonts become .ttf and PostScript (CFF) fonts .otf: the outlines themselves aren't converted, so TTF ↔ OTF isn't possible."),
            ]
        case "add-subtitle-track":
            return [
                OptionField("language", "Language", .text(placeholder: "e.g. en, fr, pt-BR (empty = from the file name)", optional: false),
                            help: "For subtitle files whose names don't say, like “Film.srt”. “Film.fr.srt” is read as French."),
                OptionField("showByDefault", "Show the first track when the video starts", .toggle,
                            help: "Viewers can still switch subtitles off or pick another language."),
                OptionField("keepExisting", "Keep subtitles already in the video", .toggle, advanced: true),
            ]
        case "watermark-video":
            return [
                OptionField("kind", "Watermark", .choice([
                    .init("text", "Text"),
                    .init("logo", "Logo"),
                ])),
                OptionField("text", "Text", .text(placeholder: "e.g. © Jane Doe or @yourname", optional: false),
                            visibleWhen: .init("kind", in: ["text"])),
                OptionField("textSize", "Text size", .integer(range: 1...50, unit: "% of the shorter side", optional: false),
                            visibleWhen: .init("kind", in: ["text"])),
                OptionField("color", "Colour", .color, visibleWhen: .init("kind", in: ["text"])),
                OptionField("logoPath", "Logo", .file(allowedExtensions: ["png", "jpg", "jpeg", "heic", "tiff", "webp"]),
                            help: "A PNG with a transparent background looks best.", visibleWhen: .init("kind", in: ["logo"])),
                OptionField("logoSize", "Logo size", .integer(range: 1...100, unit: "% of the shorter side", optional: false),
                            visibleWhen: .init("kind", in: ["logo"])),
                OptionField("position", "Position", .choice([
                    .init("bottomRight", "Bottom right"),
                    .init("bottomLeft", "Bottom left"),
                    .init("topRight", "Top right"),
                    .init("topLeft", "Top left"),
                    .init("center", "Centre"),
                    .init("tiled", "Tiled across"),
                ])),
                OptionField("opacity", "Opacity", .slider(range: 0.05...1, step: 0.05, lowLabel: "Faint", highLabel: "Solid")),
                OptionField("margin", "Distance from the edge", .integer(range: 0...40, unit: "% of the shorter side", optional: false),
                            advanced: true),
            ]
        case "beautify-images":
            return [
                OptionField("background", "Backdrop", .choice([
                    .init("gradient", "Gradient"),
                    .init("color", "Colour"),
                    .init("none", "None (transparent)"),
                ])),
                OptionField("gradientFrom", "Gradient from", .color, visibleWhen: .init("background", in: ["gradient"])),
                OptionField("gradientTo", "Gradient to", .color, visibleWhen: .init("background", in: ["gradient"])),
                OptionField("color", "Colour", .color, visibleWhen: .init("background", in: ["color"])),
                OptionField("padding", "Padding", .integer(range: 0...50, unit: "% of the shorter side", optional: false)),
                OptionField("cornerRadius", "Rounded corners", .integer(range: 0...50, unit: "% of the shorter side", optional: false)),
                OptionField("shadow", "Drop shadow", .toggle, help: "Shows on the padding around the picture."),
                OptionField("borderWidth", "Border", .integer(range: 0...30, unit: "% of the shorter side", optional: false)),
                OptionField("borderColor", "Border colour", .color),
                OptionField("bottomBorder", "Deeper bottom edge", .integer(range: 0...60, unit: "% of the shorter side", optional: false),
                            help: "About 20 gives the Polaroid look.", advanced: true),
                OptionField("format", "Save as", .choice([
                    .init("png", "PNG (keeps transparency)"),
                    .init("jpeg", "JPG"),
                ]), advanced: true),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
            ]
        case "side-by-side-video":
            return [
                OptionField("layout", "Layout", .choice([
                    .init("sideBySide", "Side by side"),
                    .init("stacked", "Stacked"),
                    .init("grid", "2×2 grid"),
                    .init("pictureInPicture", "Picture in picture"),
                ]), help: "Add the videos in the order you want them: left to right, top to bottom; for picture in picture, the main video first."),
                OptionField("length", "Length", .choice([
                    .init("longest", "Longest video"),
                    .init("shortest", "Shortest video"),
                ])),
                OptionField("audio", "Sound", .choice([
                    .init("first", "First video's"),
                    .init("mix", "All mixed"),
                    .init("none", "None"),
                ])),
                OptionField("insetSize", "Small video's width", .integer(range: 10...60, unit: "% of the frame", optional: false),
                            visibleWhen: .init("layout", in: ["pictureInPicture"])),
                OptionField("insetCorner", "Corner", .choice([
                    .init("bottomRight", "Bottom right"),
                    .init("bottomLeft", "Bottom left"),
                    .init("topRight", "Top right"),
                    .init("topLeft", "Top left"),
                ]), visibleWhen: .init("layout", in: ["pictureInPicture"])),
                OptionField("gap", "Gap between videos", .integer(range: 0...200, unit: "px", optional: false), advanced: true,
                            visibleWhen: .init("layout", in: ["sideBySide", "stacked", "grid"])),
                OptionField("outputName", "File name", .text(placeholder: "Named after the first video", optional: false), advanced: true),
            ]
        case "live-photo-to-video":
            return [
                OptionField("output", "Make", .choice([
                    .init("mp4", "MP4 video"),
                    .init("gif", "GIF"),
                    .init("loop", "Loop"),
                    .init("boomerang", "Boomerang (MP4)"),
                    .init("boomerangGif", "Boomerang (GIF)"),
                ]), help: "Add the photo and the .MOV exported from Photos (File > Export > Export Unmodified Original). Picking from the Photos library isn't in this version."),
                OptionField("loops", "Plays", .integer(range: 2...20, unit: "times", optional: false), visibleWhen: .init("output", in: ["loop"])),
                OptionField("gifWidth", "GIF width", .integer(range: 64...1080, unit: "px", optional: false),
                            visibleWhen: .init("output", in: ["gif", "boomerangGif"])),
                OptionField("keepSound", "Keep the sound", .toggle, visibleWhen: .init("output", in: ["mp4", "loop"])),
            ]
        case "find-large-files":
            return [
                OptionField("top", "List the largest", .integer(range: 5...500, unit: "files and folders", optional: false),
                            help: "A report only: nothing is moved or deleted. Folders macOS protects are listed with how to include them."),
                OptionField("knownPlaces", "Also check iPhone backups, installers, Xcode files and the Trash", .toggle),
                OptionField("insidePackages", "Look inside apps and photo libraries", .toggle,
                            help: "Off counts each app or library as one item.", advanced: true),
            ]

        // Next 50: week 4
        case "jwt-decoder":
            return [
                OptionField("saveAs", "Save as", .choice([
                    .init("txt", "Readable report"),
                    .init("json", "JSON"),
                ])),
                OptionField("utcTimes", "Show times in UTC", .toggle, help: "Off shows them in this Mac's time zone."),
                OptionField("secret", "Secret to check the signature", .secret(placeholder: "Optional, for HS256, HS384 and HS512 tokens"),
                            help: "Checked on this Mac and never saved in the result."),
                OptionField("secretIsBase64", "Secret is base64", .toggle, advanced: true),
            ]

        // Next 50: week 6
        case "blur-background":
            return [
                OptionField("amount", "Blur", .choice([
                    .init("soft", "Soft"),
                    .init("medium", "Medium"),
                    .init("strong", "Strong"),
                ])),
                OptionField("vignette", "Darken the corners a little", .toggle, help: "A soft vignette, as portrait photos often have."),
                OptionField("metadata", "Metadata", .choice(metadataPolicies), advanced: true),
                OptionField("quality", "Quality", .slider(range: 0.3...1, step: 0.05, lowLabel: "Smaller", highLabel: "Better"),
                            help: "For JPG and HEIC photos.", advanced: true),
            ]
        case "make-pdf-fillable":
            return [
                OptionField("lines", "Lines and ____ become text fields", .toggle),
                OptionField("boxes", "Boxes become text fields", .toggle),
                OptionField("checkboxes", "Small squares and [ ] become checkboxes", .toggle),
                OptionField("previewOnly", "List the blanks only (save nothing)", .toggle,
                            help: "See which fields would be made and what they'd be called before saving."),
                OptionField("password", "Password (if locked)", .secret(placeholder: "Only for protected PDFs"), advanced: true),
            ]
        case "email-to-pdf":
            return [
                OptionField("pageSize", "Page size", .choice([
                    .init("a4", "A4"),
                    .init("letter", "Letter"),
                ])),
                OptionField("saveAttachments", "Save the attachments too", .toggle,
                            help: "In a folder next to each PDF. Either way they're listed at the top of the PDF."),
                OptionField("pageNumbers", "Page numbers", .toggle, advanced: true),
            ]
        case "translate-documents":
            return [
                OptionField("target", "Translate into", .choice([.init("system", "This Mac's language")] + translationLanguages),
                            help: "Apple's translation runs on this Mac (macOS 15 or later). Each language is a one-time download."),
                OptionField("pdfOutput", "PDFs become", .choice([
                    .init("docx", "Word document"),
                    .init("txt", "Plain text"),
                ]), help: "A PDF's text is translated; its page layout isn't kept."),
                OptionField("source", "From", .choice([.init("auto", "Work it out")] + translationLanguages), advanced: true),
            ]
        case "merge-word-documents":
            return [
                OptionField("breakType", "Between documents", .choice([
                    .init("section", "New page, own layout"),
                    .init("page", "New page, same layout"),
                    .init("none", "No break"),
                ]), help: "Documents are joined in the order of the list. The first document's styles win when two share a name."),
                OptionField("outputName", "File name", .text(placeholder: "Merged", optional: false)),
            ]
        case "open-winmail-dat":
            return [
                OptionField("includeBody", "Also save the message itself", .toggle,
                            help: "As message.html or message.rtf, next to the attachments."),
            ]
        case "open-sqlite":
            return [
                OptionField("format", "Export to", .choice([
                    .init("xlsx", "Excel (.xlsx)"),
                    .init("csv", "CSV files"),
                    .init("json", "JSON"),
                    .init("schema", "Tables and columns only"),
                ])),
                OptionField("tables", "Tables", .text(placeholder: "All, or names separated by commas", optional: false),
                            help: "The result lists every table, so you can pick some and run it again."),
                OptionField("includeViews", "Include views", .toggle, help: "Saved queries, exported like tables."),
                OptionField("schemaReport", "Save the list of tables and columns", .toggle,
                            visibleWhen: .init("format", in: ["xlsx", "csv", "json"])),
            ]

        // Next 50: week 5
        case "url-encode":
            return [
                OptionField("action", "Do", .choice([
                    .init("decode", "Decode %20 codes"),
                    .init("encodeComponent", "Encode a value"),
                    .init("encodeURL", "Encode a whole link"),
                    .init("queryList", "List the parameters"),
                    .init("decodeHTML", "HTML entities to text"),
                    .init("encodeHTML", "Text to HTML entities"),
                ]), help: "Type or paste text below, or drop text files. The result is ready to copy."),
                OptionField("eachLine", "Each line on its own", .toggle,
                            help: "For a list of links or values. Off treats the whole text as one."),
                OptionField("spaceAsPlus", "Spaces as + (forms and query strings)", .toggle,
                            visibleWhen: .init("action", in: ["decode", "encodeComponent"])),
                OptionField("encodeNonASCII", "Also encode accents and symbols as &#…;", .toggle,
                            visibleWhen: .init("action", in: ["encodeHTML"])),
            ]
        case "regex-tester":
            return [
                OptionField("pattern", "Pattern", .text(placeholder: #"e.g. (\w+)@(\w+)\.com"#, optional: false),
                            help: "The same regular expressions as Batch Rename (ICU). Type the sample text below, or drop text files."),
                OptionField("ignoreCase", "Ignore upper and lower case", .toggle),
                OptionField("anchorsMatchLines", "^ and $ match each line", .toggle),
                OptionField("replace", "Replace the matches", .toggle),
                OptionField("replacement", "Replace with", .text(placeholder: "$1 for group 1; empty deletes the matches", optional: false),
                            visibleWhen: .init("replace", in: ["true"])),
                OptionField("dotMatchesLineBreaks", ". matches line breaks too", .toggle, advanced: true),
                OptionField("allowComments", "Ignore spaces and # comments in the pattern", .toggle, advanced: true),
            ]

        // Next 50: week 1
        case "word-counter":
            return [
                OptionField("saveAs", "Save", .choice([
                    .init("none", "Nothing (just show it)"),
                    .init("txt", "A report (.txt)"),
                    .init("csv", "A spreadsheet (.csv)"),
                ]), help: "The counts always show in the results. Your files are never changed."),
                OptionField("readingSpeed", "Reading speed", .integer(range: 50...1000, unit: "words a minute", optional: false), advanced: true),
                OptionField("speakingSpeed", "Speaking speed", .integer(range: 50...1000, unit: "words a minute", optional: false), advanced: true),
            ]
        case "base64":
            return [
                OptionField("direction", "Do", .choice([
                    .init("auto", "Work it out"),
                    .init("encode", "Encode"),
                    .init("decode", "Decode"),
                ]), help: "Work it out decodes .b64 files, data: addresses and Base64 text, and encodes everything else."),
                OptionField("encodeAs", "Encode as", .choice([
                    .init("b64", "Base64 text (.b64)"),
                    .init("datauri", "Data URI (for HTML and CSS)"),
                ]), visibleWhen: .init("direction", in: ["auto", "encode"])),
                OptionField("lineBreaks", "Break lines every 76 characters", .toggle, advanced: true,
                            visibleWhen: .init("encodeAs", in: ["b64"])),
                OptionField("urlSafe", "URL-safe (- and _ instead of + and /)", .toggle, advanced: true,
                            visibleWhen: .init("encodeAs", in: ["b64"])),
            ]
        case "uuid-generator":
            return [
                OptionField("version", "Kind", .choice([
                    .init("v4", "Random (v4)"),
                    .init("v7", "Time-ordered (v7)"),
                ]), help: "Version 7 UUIDs sort in the order they were made, which databases like."),
                OptionField("count", "How many", .integer(range: 1...100000, unit: nil, optional: false),
                            help: "For Make UUIDs. A dropped list gets one for each line or row."),
                OptionField("saveAs", "Save as", .choice([
                    .init("txt", "Text (.txt)"),
                    .init("csv", "Spreadsheet (.csv)"),
                ])),
                OptionField("uppercase", "Capital letters", .toggle),
                OptionField("hyphens", "Hyphens", .toggle),
                OptionField("braces", "In braces {…}", .toggle, advanced: true),
            ]
        default:
            return []
        }
    }

    // MARK: Shared choices

    static let qualityLevels: [OptionField.Choice] = [
        .init("light", "Light"),
        .init("balanced", "Balanced"),
        .init("strong", "Strong"),
    ]

    static let obscureStyles: [OptionField.Choice] = [
        .init("blur", "Blur"),
        .init("pixelate", "Pixelate"),
        .init("black", "Black out"),
    ]

    static let videoCodecs: [OptionField.Choice] = [
        .init("h264", "H.264 (plays everywhere)"),
        .init("hevc", "HEVC (smaller)"),
    ]

    static let translationLanguages: [OptionField.Choice] =
        SubtitleTranslation.languages.map { OptionField.Choice($0.id, $0.name) }

    static let videoContainers: [OptionField.Choice] = [
        .init("mp4", "MP4"),
        .init("mov", "MOV"),
    ]

    static let metadataPolicies: [OptionField.Choice] = [
        .init("keep", "Keep"),
        .init("stripLocation", "Remove location"),
        .init("stripAll", "Remove all"),
    ]

    static let imageFormats: [OptionField.Choice] = [
        .init("jpeg", "JPG"),
        .init("png", "PNG"),
        .init("heic", "HEIC"),
        .init("webp", "WebP"),
        .init("tiff", "TIFF"),
    ]

    static let pageSizes: [OptionField.Choice] = [
        .init("fit", "Fit each image"),
        .init("a4", "A4"),
        .init("letter", "Letter"),
    ]
}
