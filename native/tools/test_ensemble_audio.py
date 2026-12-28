"""Check the independent sketches at their actual WAV output."""
import json
from pathlib import Path
import sys
import wave
import numpy as np
from ensemble_reference import chords, sr, root

folder=Path(sys.argv[1])
hz=json.loads((root/'Sources/ClauraKit/Presets/earth.json').read_text())['frequency']
report={}
for name in [*chords,'ensemble']:
    with wave.open(str(folder/(name+'.wav')),'rb') as w:
        duration=56 if name=='ensemble' else 5
        assert (w.getnchannels(),w.getsampwidth(),w.getframerate(),w.getnframes())==(2,2,sr,sr*duration)
        y=np.frombuffer(w.readframes(w.getnframes()),dtype='<i2').reshape(-1,2)/32768
    assert abs(y).max()<.8 and abs(y[[0,-1]]).max()<1e-4
    mid=y.mean(axis=1)
    assert np.mean(mid*mid)>.55*np.mean(y*y)
    window=mid[:5*sr]*np.hanning(5*sr)
    magnitude=np.abs(np.fft.rfft(window,10*sr))
    peaks=[]
    for r in (chords[name][0] if name in chords else [1]):
        target=hz*r
        i=round(target*10)
        j=i-8+int(np.argmax(magnitude[i-8:i+9]))
        assert abs(j/10-target)<.21 and magnitude[j]>.03*magnitude.max()
        peaks.append(j/10)
    report[name]=dict(seconds=duration,hz=peaks,peakDBFS=round(float(20*np.log10(abs(y).max())),2),
                      maxStep=round(float(abs(np.diff(y,axis=0)).max()),6))
print(json.dumps(report,indent=2))
