"""Generate the five source documents, also read directly by SwiftPM and the hooks."""
from pathlib import Path
import json
folder=Path(__file__).resolve().parents[1]/'Sources/ClauraKit/Presets'
knobs='frequency warmth depth movement space complexity particles pinkNoise brownNoise breath breathPeriodSeconds evolutionSeconds maxVoices foundation field width brightness subbass'.split()
rows={
'earth':[136.10,80,60,20,60,30,10,12,4,40,12,280,5,88,41,21,17,20],
'water':[210.42,52,36,68,77,53,55,18,6,72,10,165,5,64,54,79,42,0],
'air':[272.20,31,9,39,67,29,14,32,0,51,14,214,4,44,44,90,77,0],
'fire':[126.22,68,42,82,47,74,71,14,8,57,9,135,6,74,64,53,61,12],
'space':[68.05,86,31,12,95,32,6,11,6,28,16,300,4,79,49,82,31,8]}
palette={
    'earth':([52,22,17,30,13,0,8],['cello','clarinet','horn','pad']),
    'water':([32,39,10,28,18,44,5],['violin','flute','flugelhorn','glass']),
    'air':([24,52,8,30,0,8,38],['violin','flute','horn','pad']),
    'fire':([45,28,36,31,7,0,9],['cello','clarinet','flugelhorn','glass']),
    'space':([32,13,20,56,0,12,10],['cello','flute','horn','pad'])}
for name,row in rows.items():
    levels, voices=palette[name]
    channels=[dict(voice=v,level=levels[i],pan=[-28,25,12,-10,0,-12,16][i],
                   color=[40,55,29,48,42,35,30][i],swell=[65,40,75,82,30,74,64][i],
                   response=[75,80,90,65,35,40,50][i],octave=0,muted=False)
              for i,v in enumerate(voices+['rain','ocean','wind'])]
    cfg=dict(channels=channels,stopVoice='bells',stopLevel=28,inputVoice='droplets',inputLevel=24,permissionVoice='bronze',permissionLevel=26,engine='generative',preset=name,mode='adaptive',seed=13610,volume=15,
        harmonics=[.25,.5,1,1.5,2,2.5,3,4,6,8],**dict(zip(knobs,row,strict=True)),
        schumannModulation=False,fadeInSeconds=5,fadeOutSeconds=8,adaptiveIdleGain=.25,
        limiterEnabled=True,enabled=True,muted=False,sound='birds',threshold=5,hysteresis=10,max_stale=75)
    (folder/(name+'.json')).write_text(json.dumps(cfg,indent=2)+'\n')
