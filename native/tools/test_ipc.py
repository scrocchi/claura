"""Exercise the real hook sender on a private loopback address, no audio daemon."""
import json, os, socket, subprocess, tempfile
from pathlib import Path
with tempfile.TemporaryDirectory(dir='/private/tmp') as folder:
    path=Path(folder)
    original=Path(__file__).resolve().parents[1]/'bin/send-event.pl'
    isolated=path/'send-event.pl'
    isolated.write_text(original.read_text().replace('/private/tmp/claura-$<',folder))
    with socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM) as sock:
        sock.bind(str(path/'audio.sock'))
        sock.settimeout(2)
        subprocess.run(['/usr/bin/perl',isolated,'reading','Panel-42',str(os.getpid())],check=True)
        assert json.loads(sock.recv(1024))=={'id':'panel-42','kind':'reading','pid':os.getpid()}
        os.chmod(folder,0o755)
        p=subprocess.run(['/usr/bin/perl',isolated,'idle','Panel-42','1'])
        assert p.returncode!=0
        print('PASS private Unix datagram, normalized panel ID, rejection of open directory')
