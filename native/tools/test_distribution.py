"""Install from the actual zip without touching live preferences, hooks or audio."""
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[1]
archive = max((root / 'Dist').glob('Claura-*-macOS-*.zip'), key=lambda p:p.stat().st_mtime)
with tempfile.TemporaryDirectory(dir='/private/tmp',prefix='claura-check-') as folder:
    path = Path(folder)
    home = path / 'Test Home'
    cursor = home / '.cursor'
    cursor.mkdir(parents=True)
    data = home / 'data'
    ipc = path / 'ipc'
    ipc.mkdir(mode=0o700)
    env = dict(os.environ, HOME=str(home), CLAURA_DATA=str(data), CLAURA_SOCKET_DIR=str(ipc), CLAURA_SCAN="0",
               CLAURA_CURSOR_DIR=str(cursor))
    bin_dir = home / '.local/bin'
    cli = bin_dir / 'claura'
    dist = path / 'Claura'

    def run(*args, payload='', code=0):
        result = subprocess.run(args,env=env,text=True,input=payload,capture_output=True,timeout=15)
        assert result.returncode == code, (args,result.returncode,result.stderr,result.stdout[:200])
        return result.stdout

    def command(*args):
        return json.loads(run(cli,*args))

    run('/usr/bin/ditto','-x','-k',archive,path)
    run(dist/'Install.command')
    assert command('mute')['config']['muted']
    run(dist/'Install.command')
    assert command('status')['config']['muted']
    assert run(cli,'list-presets').split()==['earth','water','air','fire','space']
    assert command('set','mode','reactive')['config']['mode']=='reactive'
    assert command('mix','rain','level','19')['config']['channels'][4]['level']==19
    run(cli,'set','volume','101',code=1)
    run(cli,'mix','strings','voice','horn',code=1)
    assert command('preset','air')['config']['frequency']==272.2
    config = command('status')['config']
    config['channels'][0]['voice']='violin'
    run(cli,'studio',payload=json.dumps(dict(op='update',config=config)))
    command('save','test')
    command('preset','water')
    assert command('load','test')['config']['channels'][0]['voice']=='violin'
    run(cli,'load','../bad',code=1)
    run(cli,'render','--preset','earth','--duration','2','--output',path/'sample.wav')
    assert (path/'sample.wav').stat().st_size > 100000
    print('PASS zip, install, update, bundled resources, mixer, scenes, offline WAV',flush=True)
    hooks=cursor/'hooks.json'
    original={'version':1,'hooks':{'stop':[{'command':'existing-tool'}]},'extra':True}
    hooks.write_text(json.dumps(original))
    for _ in range(2): run(cli,'connect','cursor')
    assert len(json.loads(hooks.read_text())['hooks']['stop'])==2
    assert json.loads((cursor/'hooks.json.before-claura').read_text())==original
    run(cli,'disconnect','cursor')
    assert json.loads(hooks.read_text())==original
    hooks.write_text('invalid')
    run(cli,'connect','cursor',code=1)
    assert hooks.read_text()=='invalid'
    hooks.write_text(json.dumps(original))
    print('PASS hook merge, backup, repeated connection, removal and invalid config',flush=True)
    address=ipc/'audio.sock'
    with socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM) as listener:
        listener.bind(str(address))
        listener.settimeout(2)
        def take(): return json.loads(listener.recv(8192))
        for provider in ['cursor','claude']:
            for raw,kind in [('preToolUse','reading'),('stop','complete'),('sessionEnd','end')]:
                body=dict(hook_event_name=raw,session_id='private',tool_name='Read',prompt='private')
                assert json.loads(run(cli,'hook',provider,payload=json.dumps(body)))=={}
                packet=take()
                assert packet['kind']==kind and 'private' not in str(packet)
                assert set(packet)=={'kind','id'}
        for provider in ['claude','cursor']:
            for raw,tool,kind in [('preToolUse','AskUserQuestion','input'),('PermissionRequest','Edit','permission'),
                                  ('PermissionRequest','AskUserQuestion','input'),('Notification','','idle')]:
                body=dict(hook_event_name=raw,conversation_id='example',tool_name=tool)
                run(cli,'hook',provider,payload=json.dumps(body))
                assert take()['kind']==kind
        for kind in ['input','permission']:
            run(cli,'hook','generic',payload=json.dumps(dict(kind=kind,id='one')))
            assert take()==dict(kind=kind,id='one')
        run(cli,'hook','generic',payload='{"kind":"planning","id":"One"}')
        assert take()=={'kind':'planning','id':'one'}
        run(cli,'hook','generic',payload='{"kind":"stop","id":"one"}',code=1)
        assert run(cli,'run','--','/usr/bin/printf','%s','hello *')=='hello *'
        assert [take()['kind'] for _ in range(3)]==['tool','complete','end']
        run(cli,'run','/bin/sh','-c','exit 17',code=17)
        assert [take()['kind'] for _ in range(3)]==['tool','error','end']
    address.unlink()
    print('PASS private event mapping, content minimization, stdout, args and exit codes',flush=True)
    run(cli,'emit','start','first')
    inode=address.stat().st_ino
    run(cli,'emit','writing','second')
    def studio(op, session=None, **kwargs):
        return json.loads(run(cli,'studio',payload=json.dumps(dict(op=op,session=session,**kwargs))))
    def wait_for(expected):
        for _ in range(30):
            if {r['id'] for r in command('sessions')}==set(expected): return
            time.sleep(.05)
        raise AssertionError(command('sessions'))
    wait_for(['first','second'])
    assert studio('master',enabled=True)['config']['muted']
    assert studio('preset','first',name='space')['config']['preset']=='space'
    assert studio('muteSession','second',muted=True)['sessionMuted']
    assert studio('status','second')['config']['preset']=='air'
    assert command('status')['config']['muted']
    assert command('status')['config']['preset']=='air'
    assert {r['id'] for r in command('sessions') if r['custom']}=={'first'}
    assert {r['id'] for r in command('sessions') if r['muted']}=={'second'}
    assert studio('resetSession','first')['config']['preset']=='air'
    assert not studio('status','first')['custom']
    run(cli,'studio',payload='{"op":"preset","name":"fire","session":"../settings"}',code=1)
    assert command('status')['config']['muted']
    print('PASS session list and isolated edits while muted, reset and invalid ID',flush=True)
    run(cli,'emit','end','first')
    wait_for(['second'])
    time.sleep(2.5)
    assert address.stat().st_ino==inode
    run(cli,'emit','end','second')
    for _ in range(60):
        if not address.exists(): break
        time.sleep(0.1)
    assert not address.exists()
    wait_for([])
    print('PASS on-demand muted engine, shared ownership and automatic shutdown',flush=True)
    run(cli,'connect','cursor')
    run(dist/'Uninstall.command')
    assert not cli.is_symlink() and not (bin_dir/'claura-engine').is_symlink()
    assert (data/'saved/test.json').exists() and json.loads(hooks.read_text())==original
    print('PASS uninstall, preserved scenes and external hooks')
