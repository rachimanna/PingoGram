#!/usr/bin/env python3
"""Runs the voice networks on a Mac and compares them with what the original ones gave. Needs coremltools."""
import pathlib
import sys
import time

import coremltools
import numpy

here = pathlib.Path(__file__).parent
known = numpy.load(here / "check.npz")
bad = False
for name, inputs, output in (
    ("PingoVoice", {k: known[k] for k in ("spectrum", "noise", "mine", "theirs")}, "wave"),
    ("PingoVoiceId", {"spectrum": known["idspec"]}, "voice"),
):
    for units in ("CPU_ONLY", "CPU_AND_NE", "ALL"):
        started = time.time()
        model = coremltools.models.MLModel(str(here / f"{name}.mlpackage"), compute_units=coremltools.ComputeUnit[units])
        loaded = time.time() - started
        times = []
        for _ in range(12):
            started = time.time()
            result = model.predict(inputs)[output]
            times.append(time.time() - started)
        like = float(numpy.corrcoef(result.ravel(), known[output].ravel())[0, 1])
        line = f"{name} {units}: alike {like:.4f}, loads in {loaded:.1f} s, runs in {numpy.median(times) * 1000:.1f} ms (first {times[0] * 1000:.0f})"
        print("::notice::" + line, flush=True)
        bad |= not like > 0.9
sys.exit(bad)
