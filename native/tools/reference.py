"""Independent NumPy listening prototype. Uses the native preset documents.
No device access, samples, model calls or native build steps.
"""
from pathlib import Path
import argparse, hashlib, json, resource, time, wave
import numpy as np
from math import pi
root=Path(__file__).resolve().parents[1]
sr=48000

def smooth(x):
    a=np.clip(x,0,1)
    return a*a*(3-2*a)

def render(p,seconds,path):
    rng=np.random.default_rng(p['seed'])
    n=int(seconds*sr)
    # Sample independent smooth gradient curves at a control rate, interpolate per frame.
    t=np.arange(0,seconds+1,.02)
    def gradient(period):
        x=t/period+rng.uniform(0,1)
        i=np.floor(x).astype(int)
        g=rng.choice([-1.,1.],i[-1]+2)
        u=x-i
        return 2*((1-smooth(u))*g[i]*u+smooth(u)*g[i+1]*(u-1))
    def knob(key): return p[key]/100
    f=p['frequency']
    movement=knob('movement')
    slow=gradient(600+1200*knob('warmth'))
    tex=gradient(p['evolutionSeconds'])
    pan=gradient(180-135*movement)
    breath=np.sin(np.cumsum(2*pi*.02/np.clip(p['breathPeriodSeconds']+2*gradient(11),8,16)))
    voices=2+round((p['maxVoices']-2)*knob('complexity'))
    partials=np.array([x for x in p['harmonics'] if 1<x<=8 and x*f<5400])
    weights=(1+.42*knob('brightness')*partials)/partials
    schedule=[]
    used=[]
    for v in range(min(voices,len(partials))):
        start=-rng.uniform(0,24)
        while start<seconds:
            duration=30+90*(.68*(1-movement)+.32*rng.random())
            available=weights.copy()
            for a,b,r in used:
                if b>start and a<start+duration: available[partials==r]=0
            if available.sum()==0:
                start+=3
                continue
            r=rng.choice(partials,p=available/available.sum())
            used.append((start,start+duration,r))
            x=(t-start)/duration
            gain=smooth(4*x)*smooth(3.5*(1-x))*knob('field')*(.87+.2*knob('brightness')*r)/((1+.38*r)*np.sqrt(voices))
            phase=2*pi*r*f*(t+np.cumsum(.00019*movement*gradient(4)*.02))+rng.random()*2*pi
            schedule.append((gain,phase,knob('width')*(rng.uniform(-.54,.54)+.18*pan)))
            start+=duration
    if p['particles']:
        start=rng.uniform(20,65)
        while start<seconds:
            length=rng.uniform(3,8)
            x=(t-start)/length
            gain=smooth(x*2)*smooth(2*(1-x))*knob('particles')*.24
            schedule.append((gain,2*pi*f*rng.choice(partials)*t,knob('width')*gradient(5)*.55))
            start+=20+70*(1-knob('particles')*rng.random())
    file=wave.open(str(path),'wb')
    file.setparams((2,2,sr,n,'NONE','not compressed'))
    # Overlap-add coloured noise with a continuously changing low-pass cutoff.
    size=sr*2
    freq=np.fft.rfftfreq(size,1/sr).clip(min=1)
    window=np.sin(np.arange(size)*pi/size)
    last=np.zeros((sr,2))
    history=np.zeros((sr,2))
    for sec in range(int(seconds)):
        tt=sec+np.arange(sr)/sr
        def interp(values): return np.interp(tt,t,values)
        b=interp(breath)
        phase=2*pi*f*tt
        core=np.sin(phase)*knob('foundation')
        if .5 in p['harmonics']: core+=knob('depth')*.28*np.sin(.5*phase)
        if .25 in p['harmonics']: core+=knob('depth')*.11*knob('subbass')*np.sin(.25*phase)
        mid=.52*core
        side=core*.017*knob('width')*interp(pan)
        for amp,ph,position in schedule:
            if not np.any(amp[sec*50:(sec+1)*50+1]): continue
            y=interp(amp)*np.sin(interp(ph))
            mid+=y
            side+=y*interp(position)
        high=np.clip(1700+1400*tex[sec*50]+360*b[0]*knob('breath')+2300*(1-knob('warmth')),480,7000)
        color=(knob('pinkNoise')*np.sqrt(1200/freq)+knob('brownNoise')*310/freq)
        color*=freq/np.hypot(freq,140+80*b[0])*high/np.hypot(freq,high)
        noise=np.fft.irfft(np.fft.rfft(rng.normal(size=(size,2)),axis=0)*color[:,None],axis=0)*window[:,None]
        grain=(last+noise[:sr])*(.22+.055*tex[sec*50])
        last=noise[sr:]
        mid+=grain.mean(axis=1)
        side+=(grain[:,0]-grain[:,1])*.42*knob('width')
        y=np.column_stack((mid+side,mid-side))*(1+.045*b*knob('breath')+.019*interp(slow))[:,None]
        wet=np.zeros_like(y)
        extended=np.concatenate([history,y])
        for ch,early,delay in ((0,.0237,.1137),(1,.0371,.1493)):
            for index,lag in enumerate([early]+[delay*k for k in range(1,7)]):
                at=sr-int(sr*lag)
                wet[:,ch]+=extended[at:at+sr,ch if index%2==0 else 1-ch]*(.68**index)
        history=y
        y=y+wet*knob('space')*.108
        fade=smooth(tt/p['fadeInSeconds'])*smooth((seconds-tt)/p['fadeOutSeconds'])
        y*=.48*knob('volume')*fade[:,None]
        assert np.isfinite(y).all() and np.max(abs(y))<.95
        file.writeframesraw(np.round(y*32767).astype('<i2').tobytes())
    file.close()

def analyze(path,f,seconds):
    with wave.open(str(path),'rb') as w:
        assert (w.getnchannels(),w.getframerate(),w.getnframes())==(2,sr,sr*seconds)
        raw=w.readframes(w.getnframes())
        if w.getsampwidth()==2:
            y=np.frombuffer(raw,dtype='<i2').reshape(-1,2)/32768.
        elif w.getsampwidth()==3:
            octets=np.frombuffer(raw,dtype='u1').reshape(-1,3).astype('i4')
            signed=(octets[:,0]<<8)|(octets[:,1]<<16)|(octets[:,2]<<24)
            y=signed.reshape(-1,2)/2147483648.
        else: raise ValueError('expected stereo PCM16 or PCM24')
    assert np.max(abs(y))<.96 and np.max(abs(y[[0,-1]]))<.0001
    mid=y.mean(axis=1)
    spectrum=np.zeros(10*sr//2+1)
    for start in range(0,len(mid)-sr*10+1,sr*10):
        block=mid[start:start+sr*10]
        spectrum+=abs(np.fft.rfft(block*np.hanning(len(block))))**2
    freq=np.fft.rfftfreq(10*sr,1/sr)
    index=np.argmax(spectrum)
    delta=np.polyfit([-1,0,1],np.log(spectrum[index-1:index+2]+1e-19),2)
    peak=(index-.5*delta[1]/delta[0])*.1
    assert abs(peak-f)<.04, (f,peak)
    rms=np.sqrt(np.mean(y*y))
    db=lambda x: round(float(20*np.log10(x)),3)
    return dict(hz=round(float(peak),5),errorHz=round(float(abs(peak-f)),5),
        peakDBFS=db(abs(y).max()),rmsDBFS=db(rms),monoDBFS=db(np.sqrt(np.mean(mid*mid))),
        dc=float(np.max(abs(y.mean(axis=0)))),maximumStep=round(float(abs(np.diff(y,axis=0)).max()),6),
        energyPercent=[round(float(100*spectrum[(freq>=a)&(freq<b)].sum()/spectrum.sum()),4)
                       for a,b in [(0,40),(40,250),(250,2000),(2000,24001)]],
        sha256=hashlib.sha256(path.read_bytes()).hexdigest())

if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('--analyze-only', action='store_true')
    ap.add_argument('--directory',type=Path,default=root.parents[2]/'Previews/Claura')
    args=ap.parse_args()
    args.directory.mkdir(exist_ok=True,parents=True)
    report={}
    for name in ['earth','water','air','fire','space']:
        path=args.directory/(name+'.wav')
        p=json.loads((root/'Sources/ClauraKit/Presets'/(name+'.json')).read_text())
        start=time.process_time()
        if not args.analyze_only: render(p,120,path)
        cpu=time.process_time()-start
        memory=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
        row=analyze(path,p['frequency'],120)
        if not args.analyze_only:
            row.update(cpuSeconds=round(cpu,3),peakProcessMiB=round(memory/1048576,2))
        print(name,row,flush=True)
        report[name]=row
        (args.directory/('analysis.json' if args.analyze_only else 'measurements.json')).write_text(json.dumps(report,indent=2)+'\n')
