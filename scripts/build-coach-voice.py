#!/usr/bin/env python3
# /// script
# requires-python = ">=3.10,<3.13"
# dependencies = [
#   "en_core_web_sm @ https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl",
#   "misaki==0.9.4",
#   "num2words==0.5.14",
#   "numpy>=2,<3",
#   "onnxruntime>=1.20,<2",
#   "spacy>=3.8,<3.9",
# ]
# ///
"""Record every sentence of the motion coach with the Kokoro-82M voice.

The sentences come from `coachVoiceLines` in
lib/motion_coach/motion_voice_lines.dart. Each one becomes a small AAC file in
assets/motion/voice, and manifest.json maps the exact sentence to its file. A
file name contains a hash of the sentence and the settings, so a second run
records only what changed and deletes what is no longer said.

Usage: uv run scripts/build-coach-voice.py [--check]

--check records nothing. It measures every clip and prints the ones outside
the limits below.

Requires dart (after `flutter pub get`) and ffmpeg on the PATH. The first run
downloads the model, about 330 MB, into ~/.cache/parkiwell-coach-voice. Set
COACH_VOICE_MODEL_DIR to use another directory.
"""

import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.request

import numpy as np

REPO = pathlib.Path(__file__).resolve().parent.parent
OUTPUT = REPO / "assets/motion/voice"
MODEL_DIR = pathlib.Path(
    os.environ.get(
        "COACH_VOICE_MODEL_DIR",
        pathlib.Path.home() / ".cache/parkiwell-coach-voice",
    )
)

VOICE = "af_heart"
# The commit pins the weights, and the hashes detect a damaged download. The
# half-precision export overflows on a CPU and returns no sound for some
# sentences, so this uses the full one.
MODEL_URL = (
    "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/"
    "1939ad2a8e416c0acfeecc08a694d14ef25f2231/"
)
MODEL_FILES = {
    "onnx/model.onnx": "8fbea51ea711f2af382e88c833d9e288c6dc82ce5e98421ea61c058ce21a34cb",
    "tokenizer.json": "77a02c8e164413299b4b4c403b14f8e0e1c1b727db4d46a09d6327b861060a34",
    f"voices/{VOICE}.bin": "d583ccff3cdca2f7fae535cb998ac07e9fcb90f09737b9a41fa2734ec44a8f0b",
}

SAMPLE_RATE = 24000
# 1.0 is the natural pace of the voice. A sentence of many short words comes out
# faster than the rest and is slowed further, to SLOWEST at most. The limit
# counts syllables per second of sound, without the pauses.
SPEED = 0.8
SLOWEST = 0.65
SYLLABLES_PER_SECOND = 4.6
VOWELS = set("AIOWYæɑəɛɜɪiʊuʌɔɐᵊᵻ")

# The model distorts the start of an utterance and adds syllables to a word
# that stands alone. Each recording therefore begins with one of these, which
# is cut off at the pause after it, and a sentence of up to SHORT_SYLLABLES is
# spoken in one breath with the sentence after it.
CARRIERS = ["Are you ready?", "That is fine."]
SHORT_SYLLABLES = 4
# Sentences that use the second carrier at a pace of their own. Speech
# recognition does not hear the word "bend" in these otherwise.
RETAKES = {"Bend both elbows.": 0.75, "Keep the bend small and easy.": 0.75}

# The session screen shows a number each second while this plays, so each word
# starts one second after the last. The words come from one phrase.
COUNT = "Three. Two. One."
COUNT_SPEED = 0.85
# "Two" has a dark vowel that needs a high peak to sound as loud as the others.
# It goes into the limiter 5 dB above them, and the clip is 2 dB softer than
# the rest, which leaves it room. The numbers after each repetition match it.
WORD_LOUDNESS = [-25.0, -20.0, -25.0]
COUNT_LOUDNESS = -18.0
COUNT_MASTER = "acompressor=threshold=-24dB:ratio=2.5,alimiter=limit=-14dB:level=0"

# Seconds of silence. The lead-in covers the time a speaker takes to wake up,
# which would otherwise cut the first consonant.
LEAD_IN = 0.12
FADE = 0.008
SENTENCE_GAP = 0.45
TAIL = 0.25
LOUDNESS = -16.0
# The encoder overshoots the limiter by up to 3 dB.
PEAK_LIMIT = -4.0
# Apple's encoder comes first, and the others serve computers without it. An
# encoder can distort a single frame, which the peak of the finished file
# shows. The next one is used then.
ENCODERS = [("aac_at", "48k"), ("aac", "48k"), ("aac", "56k"), ("aac", "64k")]
PEAK = -1.0

# What the voice reads when the written form is not how a person says it. The
# key is a part of the sentence.
SPOKEN = {
    "straighter": "[straighter](/stɹˈATəɹ/)",
    # A comma is too short to separate the name of the next exercise.
    "Next, ": "Next: ",
}

# The voice is mastered for a phone speaker heard from two metres away: no
# rumble, and quiet syllables lifted.
MASTER = (
    "highpass=f=90,"
    "acompressor=threshold=-24dB:ratio=2.5:attack=8:release=120:knee=6dB"
)
# The model speaks "s", "t" and "th" almost as loud as its vowels, which sounds
# harsh on a small speaker. The band above 5 kHz has a fast compressor of its
# own. It runs after the limiter, which lowers the vowels and not the hiss.
SOFTEN = (
    "acrossover=split=5000:order=4th[low][high];"
    "[high]acompressor=threshold=-32dB:ratio=4:attack=0.1:release=40:knee=4dB"
    "[soft];"
    "[low][soft]amix=inputs=2:normalize=0"
)
# The loudest hiss against the loudest vowel, in dB. Natural speech is between
# -12 and -6.
SIBILANCE = -6.0


def coach_lines() -> list[str]:
    """Return the sentences that the app can say, in its own order."""
    program = (
        "import 'dart:convert';\n"
        "import 'package:parkiwell/motion_coach/motion_voice_lines.dart';\n"
        "void main() => print(jsonEncode(coachVoiceLines().toList()));\n"
    )
    with tempfile.TemporaryDirectory() as directory:
        main = pathlib.Path(directory) / "lines.dart"
        main.write_text(program)
        packages = REPO / ".dart_tool/package_config.json"
        result = subprocess.run(
            ["dart", f"--packages={packages}", str(main)],
            check=True,
            capture_output=True,
            text=True,
        )
    return json.loads(result.stdout)


def digest(*values: object) -> str:
    return hashlib.sha256(json.dumps(values).encode()).hexdigest()[:8]


def raw_digest(line: str) -> str:
    """Identify the speech before mastering."""
    return digest(
        spoken_form(line), VOICE, MODEL_FILES["onnx/model.onnx"],
        SPEED, SLOWEST, SYLLABLES_PER_SECOND, SHORT_SYLLABLES, CARRIERS,
        COUNT_SPEED, LEAD_IN, FADE, SENTENCE_GAP, TAIL,
        *([RETAKES[line]] if line in RETAKES else []),
        *([COUNT_LOUDNESS, WORD_LOUDNESS, COUNT_MASTER] if line == COUNT else []),
    )  # fmt: skip


def file_name(line: str) -> str:
    name = digest(
        line, raw_digest(line), MASTER, SOFTEN,
        target_loudness(line), PEAK_LIMIT, PEAK, ENCODERS,
    )
    slug = re.sub(r"[^a-z0-9]+", "-", line.lower().replace("'", ""))
    return f"{slug.strip('-')[:40].strip('-')}-{name}.m4a"


def spoken_form(line: str) -> str:
    for written, spoken in SPOKEN.items():
        line = line.replace(written, spoken)
    return line if line[-1] in ".?!" else line + "."


class Kokoro:
    """The text-to-speech model with one voice."""

    def __init__(self) -> None:
        import onnxruntime
        from misaki import en

        paths = {name: download(name) for name in MODEL_FILES}
        options = onnxruntime.SessionOptions()
        options.intra_op_num_threads = 4
        self._session = onnxruntime.InferenceSession(
            str(paths["onnx/model.onnx"]),
            options,
            providers=["CPUExecutionProvider"],
        )
        tokenizer = json.loads(paths["tokenizer.json"].read_text())
        self._vocabulary = tokenizer["model"]["vocab"]
        self._styles = np.fromfile(
            paths[f"voices/{VOICE}.bin"], dtype=np.float32
        ).reshape(-1, 1, 256)
        self._phonemize = en.G2P(trf=False, british=False, fallback=None)

    def say(self, text: str) -> np.ndarray:
        """Return the samples of [text] without silence around it."""
        syllables = self.syllables(text)
        speed = RETAKES.get(text, SPEED)
        for carrier in CARRIERS[text in RETAKES :]:
            spoken = self.speak(f"{carrier} {text}", speed)
            samples = after_first_pause(spoken)
            if samples is None:
                continue
            pace = syllables / (np.count_nonzero(is_loud(samples)) / 100)
            if pace > SYLLABLES_PER_SECOND:
                slower = max(SLOWEST, speed * SYLLABLES_PER_SECOND / pace)
                spoken = self.speak(f"{carrier} {text}", slower)
                samples = after_first_pause(spoken)
            if samples is not None:
                return samples
        raise ValueError(f"No pause after any carrier: {text!r}")

    def count(self) -> np.ndarray:
        """Return the three numbers, each starting on its second."""
        spoken = self.speak(COUNT, COUNT_SPEED)
        words = [spoken[a:b] for a, b in loud_parts(spoken, 0.04)]
        if len(words) != 3:
            raise ValueError(f"The count has {len(words)} parts")
        result = silence(3 + TAIL)
        for second, word in enumerate(words):
            # The burst of the "t" would make the limiter lower all of "two",
            # so each word is limited alone before their loudness is matched.
            data, _ = ffmpeg(
                *RAW, "-i", "-", "-af", COUNT_MASTER, *RAW, "-",
                data=level(word).tobytes(),
            )
            word = np.frombuffer(data, dtype=np.float32)
            word = word * 10 ** ((WORD_LOUDNESS[second] - momentary(word)) / 20)
            start = second * SAMPLE_RATE
            result[start : start + len(word)] = word
        return result

    def syllables(self, text: str) -> int:
        return sum(symbol in VOWELS for symbol in self._phonemes(text))

    def speak(self, text: str, speed: float) -> np.ndarray:
        tokens = [self._vocabulary[symbol] for symbol in self._phonemes(text)]
        return self._speak(tokens, speed)

    def _phonemes(self, text: str) -> str:
        phonemes, _ = self._phonemize(text)
        # Words outside the dictionary come back as this mark, and the voice
        # would skip them. Give such a word a spelling in SPOKEN.
        if "❓" in phonemes:
            raise ValueError(f"No pronunciation: {text!r} -> {phonemes}")
        return phonemes

    def _speak(self, tokens: list[int], speed: float) -> np.ndarray:
        samples = self._session.run(
            None,
            {
                "input_ids": np.array([[0, *tokens, 0]], dtype=np.int64),
                "style": self._styles[len(tokens)],
                "speed": np.array([speed], dtype=np.float32),
            },
        )[0]
        samples = np.asarray(samples, dtype=np.float32).reshape(-1)
        if not np.isfinite(samples).all():
            raise ValueError(f"The model returned no sound for {tokens}")
        return samples


def download(name: str) -> pathlib.Path:
    path = MODEL_DIR / pathlib.Path(name).name
    if not path.exists():
        MODEL_DIR.mkdir(parents=True, exist_ok=True)
        print(f"Downloading {name}", file=sys.stderr)
        partial = path.with_suffix(".partial")
        urllib.request.urlretrieve(MODEL_URL + name, partial)
        partial.rename(path)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != MODEL_FILES[name]:
        raise ValueError(f"{path} has an unexpected hash: {digest}")
    return path


def is_loud(samples: np.ndarray, floor: float = 0.0125) -> np.ndarray:
    """Return for each 10 ms whether it is speech. [floor] is about -38 dB."""
    window = SAMPLE_RATE // 100
    count = len(samples) // window
    blocks = samples[: count * window].reshape(count, window)
    levels = np.sqrt((blocks**2).mean(axis=1))
    return levels > np.abs(samples).max() * floor


def loud_parts(samples: np.ndarray, pause: float) -> list[tuple[int, int]]:
    """Return the start and end sample of each stretch between pauses.

    The bounds reach into the pause, where soft consonants begin and end.
    """
    loud = is_loud(samples)
    indices = np.flatnonzero(loud)
    breaks = np.flatnonzero(np.diff(indices) > pause * 100)
    starts = [indices[0], *indices[breaks + 1]]
    ends = [*indices[breaks], indices[-1]]
    window = SAMPLE_RATE // 100
    parts = []
    for index, (start, end) in enumerate(zip(starts, ends)):
        earliest = (ends[index - 1] + start) // 2 if index > 0 else 0
        last = index + 1 == len(starts)
        latest = len(loud) if last else (end + starts[index + 1]) // 2
        parts.append(
            (max(earliest, start - 3) * window, min(latest, end + 9) * window)
        )
    return parts


def after_first_pause(samples: np.ndarray) -> np.ndarray | None:
    """Return what follows the carrier, or None when no pause follows it."""
    indices = np.flatnonzero(is_loud(samples))
    gaps = np.diff(indices)
    # Every carrier ends 0.6 to 1.25 s after it starts. A later pause belongs
    # to the sentence.
    ended = indices[:-1] - indices[0]
    gaps[(ended < 60) | (ended > 125)] = 0
    longest = int(np.argmax(gaps))
    # A shorter gap can be a stop consonant inside a word.
    if gaps[longest] < 12:
        return None
    start = indices[longest + 1]
    lead = min(4, gaps[longest] // 2)
    window = SAMPLE_RATE // 100
    return samples[(start - lead) * window : (indices[-1] + 9) * window]


def level(samples: np.ndarray) -> np.ndarray:
    """Bring speech to a common loudness and fade both ends."""
    active = np.abs(samples) > 0.05 * np.abs(samples).max()
    result = samples * (0.1 / np.sqrt((samples[active] ** 2).mean()))
    fade = round(FADE * SAMPLE_RATE)
    result[:fade] *= np.linspace(0, 1, fade)
    result[-fade:] *= np.linspace(1, 0, fade)
    return result


def silence(seconds: float) -> np.ndarray:
    return np.zeros(round(seconds * SAMPLE_RATE), dtype=np.float32)


def record_once(voice: Kokoro, line: str) -> np.ndarray:
    """Return the recording from the cache, so mastering can change alone."""
    path = MODEL_DIR / "raw" / f"{raw_digest(line)}.npy"
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        np.save(path, record(voice, line))
    return np.load(path)


def record(voice: Kokoro, line: str) -> np.ndarray:
    # The words of [loud_parts] begin 30 ms before the sound does.
    lead_in = silence(LEAD_IN - 0.03)
    if line == COUNT:
        return np.concatenate([lead_in, voice.count()])
    breaths: list[str] = []
    joins = False
    for sentence in re.split(r"(?<=[.?!])\s+", spoken_form(line)):
        if joins:
            breaths[-1] += f" {sentence}"
        else:
            breaths.append(sentence)
        joins = voice.syllables(sentence) <= SHORT_SYLLABLES
    parts = [lead_in]
    for index, breath in enumerate(breaths):
        if index > 0:
            parts.append(silence(SENTENCE_GAP))
        parts.append(level(voice.say(breath)))
    parts.append(silence(TAIL))
    return np.concatenate(parts)


def ffmpeg(*arguments: str, data: bytes | None = None) -> tuple[bytes, str]:
    result = subprocess.run(
        ["ffmpeg", "-hide_banner", "-nostdin", "-y", *arguments]
        if data is None
        else ["ffmpeg", "-hide_banner", "-y", *arguments],
        input=data,
        capture_output=True,
    )
    log = result.stderr.decode()
    if result.returncode != 0:
        raise RuntimeError(log)
    return result.stdout, log


RAW = ["-f", "f32le", "-ar", str(SAMPLE_RATE), "-ac", "1"]


def loudness(source: list[str], data: bytes | None = None) -> tuple[float, float]:
    """Return the integrated loudness in LUFS and the true peak in dBTP."""
    # The measurement needs 0.4 s blocks, so a short word gets a longer tail.
    # Silence is gated out and does not change the result.
    _, log = ffmpeg(
        *source, "-af", "apad=pad_dur=1,ebur128=peak=true", "-f", "null", "-",
        data=data,
    )
    summary = log[log.rindex("Summary:") :]
    return (
        float(re.search(r"I:\s+(-?[\d.]+|-inf) LUFS", summary)[1]),
        float(re.search(r"Peak:\s+(-?[\d.]+|-inf) dBFS", summary)[1]),
    )


def target_loudness(line: str) -> float:
    is_number = line == COUNT or " " not in line
    return COUNT_LOUDNESS if is_number else LOUDNESS


def momentary(word: np.ndarray) -> float:
    """Return the loudest 0.4 s of a word in LUFS. Its length has no effect."""
    data = np.concatenate([silence(0.4), word]).tobytes()
    _, log = ffmpeg(
        *RAW, "-i", "-", "-af", "apad=pad_dur=1,ebur128", "-f", "null", "-",
        data=data,
    )
    return max(float(value) for value in re.findall(r"M:\s*(-?[\d.]+)", log))


def master(samples: np.ndarray, path: pathlib.Path, target: float) -> None:
    """Filter, set the loudness, and encode one recording."""
    data, _ = ffmpeg(
        *RAW, "-i", "-", "-af", MASTER, *RAW, "-", data=samples.tobytes()
    )
    # The limiter lowers the loudness a little, so the gain settles in steps.
    gain = 0.0
    for _ in range(8):
        chain = f"volume={gain:.2f}dB,alimiter=limit={PEAK_LIMIT}dB:level=0,{SOFTEN}"
        leveled, _ = ffmpeg(*RAW, "-i", "-", "-af", chain, *RAW, "-", data=data)
        measured, _ = loudness([*RAW, "-i", "-"], leveled)
        if abs(measured - target) < 0.2:
            break
        gain += target - measured
    for encoder, bit_rate in ENCODERS:
        try:
            ffmpeg(
                *RAW, "-i", "-", "-c:a", encoder, "-b:a", bit_rate,
                "-map_metadata", "-1",
                "-fflags", "+bitexact", "-flags:a", "+bitexact",
                "-movflags", "+faststart", str(path),
                data=leveled,
            )
        except RuntimeError as error:
            if "Unknown encoder" not in str(error):
                raise
            continue
        if loudness(["-i", str(path)])[1] <= PEAK:
            return
    raise RuntimeError("Every encoder clips this recording")


def sibilance(samples: np.ndarray) -> float:
    """Return the loudest hiss relative to the loudest vowel, in dB."""
    window = SAMPLE_RATE // 100
    count = len(samples) // window
    blocks = samples[: count * window].reshape(count, window)
    power = np.abs(np.fft.rfft(blocks * np.hanning(window), axis=1)) ** 2
    pitch = np.fft.rfftfreq(window, 1 / SAMPLE_RATE)
    vowels = power[:, (pitch >= 100) & (pitch < 4000)].sum(axis=1)
    hiss = power[:, pitch >= 4500].sum(axis=1)
    return 10 * np.log10(hiss.max() / vowels.max())


def clicks(samples: np.ndarray) -> list[float]:
    """Return the times of lone jumps in quiet passages, in seconds.

    A soft consonant bends the waveform everywhere. A click bends it at one
    point, far more than the 15 ms around it.
    """
    window = SAMPLE_RATE * 15 // 1000
    bends = np.abs(np.diff(samples, n=2))
    found = []
    for start in range(0, len(bends) - window, window // 3):
        block = bends[start : start + window]
        peak = int(np.argmax(block))
        around = np.delete(block, slice(max(0, peak - 4), peak + 5))
        if block[peak] > 0.004 and block[peak] > 12 * np.max(around):
            found.append(round((start + peak) / SAMPLE_RATE, 2))
    return sorted({float(time) for time in found})


def check(clips: dict[str, str]) -> int:
    """Print every clip outside the limits, and return how many there are."""
    bad = 0
    total = 0.0
    for line, name in clips.items():
        path = OUTPUT / name
        lufs, peak = loudness(["-i", str(path)])
        data, _ = ffmpeg("-i", str(path), *RAW, "-")
        samples = np.frombuffer(data, dtype=np.float32)
        loud = np.flatnonzero(np.abs(samples) > 0.01) / SAMPLE_RATE
        parts = [samples[a:b] for a, b in loud_parts(samples, 0.2)]
        starts = np.array(
            [a / SAMPLE_RATE + 0.03 for a, _ in loud_parts(samples, 0.2)]
        )
        gaps = np.diff(np.flatnonzero(is_loud(samples))).max() / 100
        steps = [
            20 * np.log10(np.sqrt((part[np.abs(part) > 0.02] ** 2).mean()))
            for part in parts
        ]
        step = max(steps) - min(steps)
        hiss = sibilance(samples)
        if line == COUNT:
            words = [momentary(part) for part in parts]
            step = max(words) - min(words)
        seconds = len(samples) / SAMPLE_RATE
        lead, tail = loud[0], seconds - loud[-1]
        pace = len(line.split()) / (loud[-1] - loud[0])
        total += seconds
        problems = [
            text
            for wrong, text in [
                (abs(lufs - target_loudness(line)) > 1, f"loudness {lufs:.1f} LUFS"),
                (peak > PEAK, f"peak {peak:.1f} dBTP"),
                (not 0.08 <= lead <= 0.35, f"lead-in {lead:.2f} s"),
                (tail < 0.15, f"tail {tail:.2f} s"),
                (line != COUNT and pace > 4, f"pace {pace:.1f} words/s"),
                (line != COUNT and gaps > 0.8, f"pause {gaps:.2f} s"),
                (step > (2 if line == COUNT else 4), f"loudness step {step:.1f} dB"),
                (hiss > SIBILANCE, f"sibilance {hiss:.1f} dB"),
                (clicks(samples), f"click at {clicks(samples)} s"),
                (
                    line == COUNT
                    and (
                        len(starts) != 3
                        or max(abs(starts - LEAD_IN - np.arange(3))) > 0.03
                    ),
                    f"count at {np.round(starts, 2)} s",
                ),
            ]
            if wrong
        ]
        if problems:
            bad += 1
            print(f"{line}\n    {', '.join(problems)}")
    size = sum((OUTPUT / name).stat().st_size for name in clips.values())
    print(
        f"{len(clips)} clips, {total:.0f} s, {size / 1e6:.2f} MB, "
        f"{bad} outside the limits"
    )
    return bad


def main() -> None:
    clips = {line: file_name(line) for line in coach_lines()}
    missing = [line for line in clips if not (OUTPUT / clips[line]).exists()]
    if "--check" in sys.argv[1:]:
        if missing:
            sys.exit(f"{len(missing)} sentences have no recording: {missing}")
        sys.exit(1 if check(clips) else 0)

    if missing:
        voice = Kokoro()
        for index, line in enumerate(missing, 1):
            print(f"{index}/{len(missing)} {line}", file=sys.stderr)
            # Rename a finished file, so an interrupted run leaves no half clip.
            partial = OUTPUT / "partial.m4a"
            master(record_once(voice, line), partial, target_loudness(line))
            partial.rename(OUTPUT / clips[line])
    for old in set(OUTPUT.glob("*.m4a")) - {OUTPUT / n for n in clips.values()}:
        old.unlink()
    manifest = {
        "voice": f"Kokoro-82M {VOICE}",
        "license": "Apache-2.0",
        "generatedBy": "scripts/build-coach-voice.py",
        "clips": clips,
    }
    (OUTPUT / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n"
    )
    print(f"{len(clips)} sentences, {len(missing)} recorded now")


if __name__ == "__main__":
    main()
