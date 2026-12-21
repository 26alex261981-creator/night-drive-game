#!/usr/bin/env python3
"""Prepare clean, seamless idle loops from the original vehicle recordings.

The source WAVs in the repository root are never modified. Only steady idle
sections are used for continuous playback; throttle sweeps and limiter events
are deliberately excluded so they cannot recur while the car is parked.
"""
from array import array
import math
from pathlib import Path
import statistics
import sys
import wave

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "godot" / "audio" / "engines"
SPECS = (
    # Source, output, start seconds, end seconds.
    # Subaru's 2.0-5.5 s section is a falling/running transition; 11.5 s onward
    # contains throttle blips. This stable section excludes both.
    ("Subaru sound.wav", "subaru_levorg_idle_loop.wav", 6.0, 11.0),
    # The usable Honda idle settles after the first throttle blip. Stop before
    # the next rise around 2.9 s; the shorter crossfade preserves a 0.7 s loop.
    ("honda sound.wav", "honda_crz_idle_loop.wav", 2.0, 2.8),
)
TARGET_RMS = 0.105
CROSSFADE_SECONDS = 0.10
PEAK_LIMIT = 0.88


def read_pcm(path: Path):
    with wave.open(str(path), "rb") as src:
        channels = src.getnchannels()
        rate = src.getframerate()
        width = src.getsampwidth()
        if width not in (2, 3) or src.getcomptype() != "NONE":
            raise RuntimeError(f"{path.name}: expected uncompressed 16-bit or 24-bit PCM WAV")
        payload = src.readframes(src.getnframes())
        if width == 2:
            samples = array("h")
            samples.frombytes(payload)
            if sys.byteorder != "little":
                samples.byteswap()
        else:
            samples = array("h")
            for offset in range(0, len(payload), 3):
                value = int.from_bytes(payload[offset:offset + 3], "little", signed=True)
                samples.append(max(-32768, min(32767, value >> 8)))
    return channels, rate, samples


def prepare(source: str, target: str, start: float, end: float):
    channels, rate, raw = read_pcm(ROOT / source)
    start_frame = int(start * rate)
    end_frame = int(end * rate)
    source_frames = len(raw) // channels
    if start_frame < 0 or end_frame > source_frames or end_frame - start_frame < int(0.8 * rate):
        raise RuntimeError(f"{source}: selected loop range is outside the recording")

    data = [v / 32768.0 for v in raw[start_frame * channels:end_frame * channels]]
    frame_count = len(data) // channels
    fade_frames = min(int(CROSSFADE_SECONDS * rate), frame_count // 4)

    # Put a tail-to-head equal-power crossfade at the start of the file.
    # The loop end is then immediately adjacent to the first tail sample,
    # while the crossfade end is adjacent to the remaining head section.
    crossfade = []
    for frame in range(fade_frames):
        phase = (frame / max(fade_frames - 1, 1)) * (math.pi / 2.0)
        tail_gain = math.cos(phase)
        head_gain = math.sin(phase)
        tail_frame = frame_count - fade_frames + frame
        for channel in range(channels):
            tail = data[tail_frame * channels + channel]
            head = data[frame * channels + channel]
            crossfade.append(tail * tail_gain + head * head_gain)

    middle = data[fade_frames * channels:(frame_count - fade_frames) * channels]
    data = crossfade + middle

    rms = math.sqrt(sum(v * v for v in data) / len(data))
    gain = TARGET_RMS / max(rms, 1e-8)
    peak = max(abs(v * gain) for v in data)
    if peak > PEAK_LIMIT:
        gain *= PEAK_LIMIT / peak

    output = array("h", (max(-32768, min(32767, round(v * gain * 32767))) for v in data))
    if sys.byteorder != "little":
        output.byteswap()

    # Check that the loop wrap is not a larger sample jump than the source's
    # ordinary adjacent-sample changes. A small tolerance allows PCM rounding.
    seam_jumps = [
        abs(output[channel] - output[-channels + channel])
        for channel in range(channels)
    ]
    internal_jumps = [
        abs(output[i] - output[i - channels])
        for i in range(channels, len(output))
    ]
    median_jump = statistics.median(internal_jumps) if internal_jumps else 0
    if median_jump and max(seam_jumps) > median_jump * 5:
        raise RuntimeError(f"{target}: loop boundary discontinuity is too large")

    OUTPUT.mkdir(parents=True, exist_ok=True)
    destination = OUTPUT / target
    with wave.open(str(destination), "wb") as dst:
        dst.setnchannels(channels)
        dst.setsampwidth(2)
        dst.setframerate(rate)
        dst.writeframes(output.tobytes())

    duration = len(output) / channels / rate
    final_rms = math.sqrt(sum(v * v for v in output) / len(output)) / 32768.0
    final_peak = max(abs(v) for v in output) / 32768.0
    if duration < 0.7 or final_peak > PEAK_LIMIT + 0.002:
        raise RuntimeError(f"{target}: generated loop failed duration/peak validation")
    print(
        f"{target}: {duration:.2f}s idle loop, {channels}ch/{rate}Hz, "
        f"source {start:.2f}-{end:.2f}s, gain {gain:.2f}x, "
        f"RMS {20 * math.log10(final_rms):.1f} dBFS, "
        f"peak {20 * math.log10(final_peak):.1f} dBFS, "
        f"seam jump {max(seam_jumps)}"
    )


if __name__ == "__main__":
    for spec in SPECS:
        prepare(*spec)
