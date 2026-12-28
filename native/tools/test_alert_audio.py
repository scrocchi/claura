"""Check a fresh set of render-cue WAVs against Earth tuning and the expected order."""
from pathlib import Path
import sys
import wave

import numpy as np

folder = Path(sys.argv[1])
for sound, events in {
    'bells': [(0, 4), (.23, 3), (.51, 2)],
    'droplets': [(0, 2), (.29, 3)],
    'bronze': [(0, 1.5), (.18, 2), (.54, 1.5)],
    'wood': [(0, 2), (.19, 2.5), (.43, 3)],
}.items():
    with wave.open(str(folder / (sound + '.wav')), 'rb') as stream:
        assert (stream.getnchannels(), stream.getsampwidth(), stream.getframerate()) == (2, 3, 48000)
        data = np.frombuffer(stream.readframes(stream.getnframes()), np.uint8).reshape(-1, 3).astype(np.int32)
    samples = (data[:,0] + (data[:,1] << 8) + (data[:,2] << 16))
    samples = (((samples << 8) >> 8) / 8388608).reshape(-1, 2)
    peak = float(abs(samples).max())
    assert .01 < peak < .96 and abs(samples[-1200:]).max() < .0001
    mono = samples.mean(axis=1)
    sequence = []
    for start, ratio in events:
        offset = round((start+.025) * 48000)
        block = mono[offset:offset+6000]
        power = abs(np.fft.rfft(block*np.hanning(len(block)), n=96000))
        hz = np.argmax(power) * .5
        assert abs(hz - 136.1*ratio) <= 2, (sound, start, hz)
        sequence.append(float(hz))
    print(sound,sequence,round(20*np.log10(peak),2),'dBFS')
