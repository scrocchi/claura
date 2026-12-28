"""Audible score sketches, independent from the C renderer. No audio device or network."""
import argparse
import json
from pathlib import Path
import wave
import numpy as np
from reference import root, smooth, sr

chords = {
    'bloom': ((1, 1.5, 2), .35, .12),
    'chime': ((2, 3, 4), .09, .17),
    'harp': ((1.5, 2.5, 3), .12, .24),
    'halo': ((1, 2, 3), .48, .08),
}
shapes = {
    'cello': (.54,.32,.21,.13,.08), 'violin': (.7,.54,.35,.24,.17),
    'flute': (.16,.07,.04,.02,.01), 'clarinet': (.04,.63,.03,.27,.02),
    'horn': (.46,.22,.09,.04,.02), 'flugelhorn': (.61,.33,.17,.08,.05),
    'pad': (.31,.18,.14,.06,.03), 'glass': (.08,.37,.04,.02,.29),
}

def cue(t, hz, name):
    notes, attack, lag = chords[name]
    out = np.zeros_like(t)
    for j, ratio in enumerate(notes):
        phase = 2*np.pi*hz*ratio*t
        y = np.sin(phase)
        if name in ('harp','chime'):
            y += .16*np.sin(2*phase)
        x = t-j*lag
        out += y*smooth(x/attack)*smooth((2.45-x)/2.25)*.46/(1+.4*j)
    return out

def space(signal):
    result = signal.copy()
    for ch, early, delay in ((0,.0237,.1137),(1,.0371,.1493)):
        for i, lag in enumerate([early]+[delay*j for j in range(1,9)]):
            at = int(sr*lag)
            result[at:,ch] += signal[:-at,(ch+i)%2]*.105*.69**i
    return result

def write(out, name, y):
    assert np.isfinite(y).all() and np.max(np.abs(y))<.95
    with wave.open(str(out/(name+'.wav')),'wb') as f:
        f.setparams((2,2,sr,0,'NONE','not compressed'))
        f.writeframes(np.round(y*32767).astype('<i2').tobytes())
    print(name,len(y)/sr,'s',round(20*np.log10(abs(y).max()),2),'dBFS')

def render(out):
    out.mkdir(exist_ok=True,parents=True)
    p = json.loads((root/'Sources/ClauraKit/Presets/earth.json').read_text())
    rng = np.random.default_rng(p['seed'])
    hz = p['frequency']
    for name in chords:
        t = np.arange(sr*5)/sr
        dry = cue(t-.4, hz, name)
        write(out, name, .13*space(np.column_stack((dry,dry))))
    # Staged gesture timeline. Phrase boundaries remain independent of the agent.
    t = np.arange(sr*56)/sr
    master = smooth(t/4)*smooth((56-t)/5)
    y = np.zeros((len(t),2))
    drone = .24*np.sin(2*np.pi*hz*t)+.042*np.sin(np.pi*hz*t)
    y += (drone*(1+.028*np.sin(2*np.pi*t/13)))[:,None]
    gesture = np.array([[1,.48,.2,.96],[.45,1,.18,.56],[.95,.53,.56,.88],
                        [.67,.33,1,.76],[.76,.90,.74,.98],[.34]*4])
    timeline = (0,10,20,30,40,49)
    for i,strip in enumerate(p['channels'][:4]):
        expression = np.full_like(t,gesture[0,i])
        for j,at in enumerate(timeline[1:],1):
            expression += smooth((t-at)/3)*(gesture[j,i]-gesture[j-1,i])
        response = strip['response']/100
        gain = strip['level']/100*(1-response*(1-expression))
        start = -1-i*1.4
        while start<56:
            duration = 4+.09*strip['swell']+rng.random()*6
            sl = slice(max(0,int(start*sr)),int((start+duration)*sr))
            x = (t[sl]-start)/duration
            swell = strip['swell']/100
            env = smooth(x/(.08+.32*swell))*smooth((1-x)/(.24+.18*swell))
            ratio = rng.choice([1,1.25,1.5,5/3,2],p=[.26,.22,.27,.07,.18])
            phase = 2*np.pi*t[sl]*hz*ratio*[1,2,.5,1][i]
            note = np.sin(phase)
            for k,a in enumerate(shapes[strip['voice']],2):
                note += a*(.18+.0098*strip['color'])*np.sin(phase*k)*(.76+.24*env)
            pan = strip['pan']/150
            y[sl] += (.44*env*gain[sl]*note)[:,None]*np.array([1+pan,1-pan])
            start += duration
    # Overlapping FFT windows colour the procedural rain, surf and gusts.
    f = np.fft.rfftfreq(2*sr,1/sr)
    for sec in range(55):
        surge = .5+.5*np.sin(2*np.pi*sec/12)
        wind = .5+.5*np.sin(2*np.pi*sec/7.4)
        color = np.zeros_like(f)
        for low,high,g in [(850,4800,.014),(90,470+1400*surge,.043*surge),(70,500,.03*wind)]:
            color += g*f/np.hypot(f,low)*high/np.hypot(f,high)
        noise = np.fft.irfft(np.fft.rfft(rng.normal(size=(2*sr,2)),axis=0)*color[:,None],axis=0)
        y[sec*sr:(sec+2)*sr] += noise*np.sin(np.pi*np.arange(2*sr)[:,None]/(2*sr))
    y += .32*cue(t-49,hz,'bloom')[:,None]
    write(out,'ensemble',space(y)*.135*master[:,None])

if __name__=='__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('directory',type=Path)
    render(parser.parse_args().directory)
