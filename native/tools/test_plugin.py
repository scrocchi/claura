import json, os, tempfile, subprocess, unittest
from pathlib import Path
root=Path(__file__).resolve().parents[1]

class ClauraPlugin(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory(prefix='Claura test ')
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.data=self.home/'data'
        self.env=dict(os.environ,HOME=tmp.name,CLAUDE_PLUGIN_ROOT=str(root),CLAUDE_PLUGIN_DATA=str(self.data),
                      CLAUDE_CONFIG_DIR=str(self.home/'.claude'),CLAURA_DATA=str(self.data),
                      CLAURA_AGENT_PID=str(os.getpid()),CLAURA_SURFACE_ID="term-123")
        engine=self.home/'.local/bin/claura-engine'
        engine.parent.mkdir(parents=True)
        engine.write_text('#!/bin/bash\nprintf "%s\\n" "$*" >> "$HOME/events"\n')
        engine.chmod(0o700)

    def call(self,*args,valid=True):
        r=subprocess.run([root/'bin/claura-cli.sh',*args],env=self.env,capture_output=True,text=True)
        obj=json.loads(r.stdout)
        self.assertEqual((r.returncode==0,obj['ok']),(valid,valid),(r.stderr,args))
        return obj

    def hook(self,evt,tool=''):
        cmd=json.loads((root/'hooks/hooks.json').read_text())['hooks'][evt][0]['hooks'][0]['command']
        import shlex
        args=shlex.split(cmd.replace('${CLAUDE_PLUGIN_ROOT}',str(root)))
        subprocess.run(args,env=self.env,check=True,input=json.dumps(dict(session_id='a2',hook_event_name=evt,
            tool_name=tool,tool_input={'prompt':'never-forward-this'})),text=True,timeout=5)

    def test_controls_and_ranges(self):
        first=self.call()
        self.assertEqual((first['engine'],first['preset'],first['mode'],first['volume']),('generative','earth','adaptive',15))
        for name in ['earth','water','air','fire','space']:
            self.assertEqual(self.call('set','preset',name)['preset'],name)
        for key in 'volume depth warmth movement space complexity particles breath noise'.split():
            self.assertEqual(self.call('set',key,'31')['pinkNoise' if key=='noise' else key],31)
        for key,value in [('frequency','0'),('frequency','null'),('volume','200'),('mode','fast'),
                          ('engine','web'),('seed','-1'),('harmonics','[1,1]'),('maxVoices','12')]:
            self.call('set',key,value,valid=False)
        self.assertEqual(self.call('status')['volume'],31)
        self.call('save','../escape',valid=False)
        self.call('set','seed','13610')
        self.call('save','my-atmosphere')
        self.call('regenerate')
        self.assertEqual(self.call('load','my-atmosphere')['seed'],13610)
        self.assertTrue(self.call('mute')['muted'])
        self.assertFalse(self.call('off')['enabled'])
        self.assertTrue(self.call('on')['enabled'])

    def test_hooks_without_audio(self):
        sequence=[('SessionStart','','start'),('UserPromptSubmit','','prompt'),('PreToolUse','EnterPlanMode','planning'),('PreToolUse','Read','reading'),
                  ('PreToolUse','Edit','writing'),('PreToolUse','Bash','tool'),('PostToolUse','','thinking'),
                  ('SubagentStart','','subagentStart'),('SubagentStop','','subagentStop'),('StopFailure','','error'),
                  ('Stop','','complete'),('PreToolUse','AskUserQuestion','input'),('PermissionRequest','AskUserQuestion','input'),('PermissionRequest','Bash','permission'),('Notification','','idle'),('SessionEnd','','end')]
        for key,tool,_ in sequence: self.hook(key,tool)
        self.assertEqual((self.home/'events').read_text().splitlines(),
            [f'event {kind} term-123 {os.getpid()}' for _,_,kind in sequence])

    def test_partial_preset_and_path(self):
        self.data.mkdir()
        cfg=self.data/'config.json'
        cfg.write_text('{"engine":"generative","preset":"water"}')
        self.assertEqual(self.call('status')['frequency'],210.42)
        cfg.write_text('{"preset":"../earth"}')
        self.call('status',valid=False)
        cfg.write_text('{"seedPinned":"yes"}')
        self.call('status',valid=False)

    def test_mix_and_cues(self):
        for i,(group,voice) in enumerate(zip(('strings','winds','brass','synth','rain','ocean','wind'),
                                             ('violin','flute','flugelhorn','glass','rain','ocean','wind'))):
            self.assertEqual(self.call('mix',group,'voice',voice)['channels'][i]['voice'],voice)
            self.assertEqual(self.call('mix',group,'level','33')['channels'][i]['level'],33)
        self.call('mix','strings','voice','horn',valid=False)
        self.call('mix','strings','pan','-101',valid=False)
        self.call('mix','rain','octave','1',valid=False)
        self.call('mix','synth','response','101',valid=False)
        self.call('mix','synth','muted','true')
        self.call('mix','synth','pan','-64')
        self.call('set','stopLevel','101',valid=False)
        self.call('set','stopVoice','bad',valid=False)
        for voice in ['bloom','halo','harp','chime']:
            self.assertEqual(self.call('set','stopVoice',voice)['stopVoice'],voice)
        self.call('set','inputVoice','wood')
        self.call('set','permissionVoice','bronze')
        self.call('set','permissionLevel','101',valid=False)
        self.call('set','inputLevel','0')
        self.call('set','stopLevel','0')
        self.call('save','blend')
        other=self.call('set','preset','space')
        self.assertEqual((other['stopLevel'],other['stopVoice']),(0,'chime'))
        self.assertEqual((other['inputVoice'],other['permissionVoice'],other['inputLevel']),('wood','bronze',0))
        saved=self.call('load','blend')
        self.assertTrue(saved['channels'][3]['muted'])
        self.assertEqual(saved['channels'][3]['pan'],-64)

    def test_legacy_mp3(self):
        self.data.mkdir()
        (self.data/'config.json').write_text('{"volume":39,"enabled":false,"sound":"my birds"}')
        (self.data/'sounds').mkdir()
        (self.data/'sounds/my birds.mp3').write_bytes(b'ID3')
        status=self.call('status')
        self.assertEqual((status['engine'],status['volume'],status['enabled']),('mp3',39,False))
        self.assertIn('my birds',status['available_sounds'])
        self.call('set','sound','my birds')
        self.call('set','sound','missing',valid=False)
        self.hook('UserPromptSubmit')
        self.assertFalse((self.data/'state/player.pid').exists())
        self.hook('SessionEnd')
        self.assertEqual(self.call('set','engine','generative')['sound'],'my birds')

if __name__=='__main__': unittest.main()
