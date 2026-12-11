#!/usr/bin/env python3
"""One-shot speech-to-text using Moonshine (medium-streaming).

Reads a 16kHz mono 16-bit PCM WAV and prints the transcript to stdout.
The app records exactly that format, so no conversion is needed here.

We use the medium-streaming arch on purpose: it's the most accurate tier
and, unlike the non-streaming models, it doesn't fall into a repetition
loop on longer clips even through transcribe_without_streaming.

Model weights download from download.moonshine.ai on first run, then cache
locally. Usage: transcribe_moonshine.py <audio.wav>
"""
import sys
import wave

import numpy as np
from moonshine_voice import Transcriber, get_model_for_language
from moonshine_voice.moonshine_api import string_to_model_arch


def main():
    if len(sys.argv) < 2:
        print("usage: transcribe_moonshine.py <audio.wav>", file=sys.stderr)
        sys.exit(2)

    path = sys.argv[1]
    with wave.open(path, "rb") as wf:
        if wf.getframerate() != 16000 or wf.getnchannels() != 1:
            print(
                f"audio must be 16kHz mono, got {wf.getframerate()}Hz "
                f"{wf.getnchannels()}ch",
                file=sys.stderr,
            )
            sys.exit(3)
        samples = (
            np.frombuffer(wf.readframes(wf.getnframes()), dtype=np.int16).astype(
                np.float32
            )
            / 32768.0
        )

    arch = string_to_model_arch("medium-streaming")
    model_path, model_arch = get_model_for_language("en", arch)
    transcriber = Transcriber(model_path=model_path, model_arch=model_arch)
    transcript = transcriber.transcribe_without_streaming(samples.tolist(), 16000)
    text = " ".join(line.text for line in transcript.lines if line.text).strip()
    print(text)


if __name__ == "__main__":
    main()
