#!/usr/bin/env python3
"""Build seamless idle-only engine loops from the supplied source recordings.

The source WAVs remain untouched in the repository root. Only the steady,
low-throttle portions are extracted; acceleration and limiter events are not
allowed into the continuous idle loop.
"""
from array import array
import math
from pathlib import Path
import sys
import wave

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "godot" / "audio" / "engines"
SPECS = (
    # Source, output, start seconds, end seconds.
    ("Subaru sound.wav", "subaru_levorg_idle_loop.wav", 2.0, 11.7),
    ("honda sound.wav", "honda_crz_idle_loop.wav", 1.35, 3.8),
)
TARGET_RMS = 0.105
CROSSFADE_SECONDS = 0.40


def read_pcm(path: Path):
    with wave.open(str(path), "rb") as src:
        channels = src.getnchannels()
        rate = src.getframerate()
        width = src.getsampwidth()
        if width not in (2, 3) or src.getcomptype() != "NONE":
            raise RuntimeError(f"{path.name}: expected uncompressed 16-bit or 24-bit PCM WAV")
        frames = src.getnframes()
        payload = src.readframes(frames)
        if width == 2:
            samples = array("h")
            samples.frombytes(payload)
            if sys.byteorder != "little":
                samples.byteswap()
        else:
            # The Honda source is 24-bit PCM. Convert signed little-endian
            # samples to 16-bit without clipping or changing channel order.
            samples = array("h")
            for offset in range(0, len(payload), 3):
                value = int.from_bytes(payload[offset:offset + 3], "little", signed=True)
                samples.append(max(-32768, min(32767, value >> 8)))
    return channels, rate, samples


def prepare(source: str, target: str, start: float, end: float):
    channels, rate, raw = read_pcm(ROOT / source)
    start_frame = int(start * rate)
    end_frame = int(end * rate)
    if start_frame < 0 or end_frame > len(raw) // channels or end_frame - start_frame < rate:
        raise RuntimeError(f"{source}: selected loop range is outside the recording")

    data = [v / 32768.0 for v in raw[start_frame * channels:end_frame * channels]]
    frame_count = len(data) // channels
    fade_frames = min(int(CROSSFADE_SECONDS * rate), frame_count // 4)

    # Equal-power blend the end into the beginning, then remove the blended tail.
    for frame in range(fade_frames):
        phase = (frame / max(fade_frames, 1)) * (math.pi / 2.0)
        a = math.cos(phase)
        b = math.sin(phase)
        tail_frame = frame_count - fade_frames + frame
        for channel in range(channels):
            first = frame * channels + channel
            last = tail_frame * channels + channel
            data[first] = data[first] * a + data[last] * b
    del data[(frame_count - fade_frames) * channels:]

    rms = math.sqrt(sum(v * v for v in data) / len(data))
    gain = min(TARGET_RMS / max(rms, 1e-8), 3.5)
    peak = max(abs(v * gain) for v in data)
    if peak > 0.88:
        gain *= 0.88 / peak

    output = array("h", (max(-32768, min(32767, round(v * gain * 32767))) for v in data))
    if sys.byteorder != "little":
        output.byteswap()

    OUTPUT.mkdir(parents=True, exist_ok=True)
    destination = OUTPUT / target
    with wave.open(str(destination), "wb") as dst:
        dst.setnchannels(channels)
        dst.setsampwidth(2)
        dst.setframerate(rate)
        dst.writeframes(output.tobytes())

    duration = len(output) / channels / rate
    print(f"{target}: {duration:.2f}s loop, {channels}ch/{rate}Hz, "
          f"source range {start:.2f}-{end:.2f}s, gain {gain:.2f}x")


if __name__ == "__main__":
    for spec in SPECS:
        prepare(*spec)
