#!/usr/bin/env python3
"""Isolated auth regression; requires an executable $HOME/.cache and Python 3."""
import http.server
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import threading

SCRIPT = pathlib.Path(__file__).with_name('office-smoke.sh').read_text()
MARK = ' test " \\ юникод '
MARK_B = MARK.encode()
ENCODED = json.dumps(MARK, ensure_ascii=True).encode()

class Handler(http.server.BaseHTTPRequestHandler):
    bodies = []
    raw = []
    statuses = (401, 200)
    def log_message(self, *args): pass
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b'API-only mode')
    def do_POST(self):
        body = self.rfile.read(int(self.headers['Content-Length']))
        self.raw.append(body)
        try: self.bodies.append(json.loads(body))
        except (ValueError, UnicodeDecodeError):
            self.send_response(400); self.end_headers(); return
        self.send_response(self.statuses[min(len(self.bodies)-1, 1)])
        self.end_headers(); self.wfile.write(b'SENSITIVE_RESPONSE_BODY')

# Wrappers are executable boundary monitors. They never log arguments or values.
WRAPPER = r'''#!/usr/bin/python3
import os, sys
name = os.path.basename(sys.argv[0])
marker = bytes.fromhex(os.environ['TEST_MARKER_HEX'])
argv = b'\0'.join(os.fsencode(x) for x in sys.argv)
env = b'\0'.join(os.fsencode(k)+b'='+os.fsencode(v) for k,v in os.environ.items() if k != 'TEST_MARKER_HEX')
leak = marker in argv or marker in env or 'OC_PASSWORD' in os.environ
with open(os.environ['TEST_AUDIT'], 'a') as f:
    f.write(name + (' LEAK\n' if leak else ' OK\n'))
if leak: sys.exit(91)
if name == 'office-exec':
    if any('wc -l' in arg for arg in sys.argv): print('0')
    sys.exit(0)
os.execv(os.environ['REAL_'+name.upper()], [name]+sys.argv[1:])
'''

cache = pathlib.Path.home()/'.cache'
assert cache.is_dir(), '$HOME/.cache must exist'
with tempfile.TemporaryDirectory(prefix='office-smoke-regression-', dir=cache) as td:
    d = pathlib.Path(td); bindir = d/'bin'; bindir.mkdir(); tmp = d/'tmp'; tmp.mkdir()
    names = ('python3', 'curl', 'mktemp', 'grep', 'rm', 'office-exec')
    real = {}
    for name in names:
        if name != 'office-exec':
            real['REAL_'+name.upper()] = shutil.which(name)
            assert real['REAL_'+name.upper()]
        path = bindir/name; path.write_text(WRAPPER); path.chmod(0o700)
    envfile = d/'office.env'; envfile.write_text('OPENCHAMBER_UI_PASSWORD='+MARK+'\n')
    script = d/'smoke.sh'
    audit = d/'audit'
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    def run(source, statuses=(401, 200), marker=MARK, url=None, mutated=None):
        Handler.bodies=[]; Handler.raw=[]; Handler.statuses=statuses
        contents = mutated if mutated is not None else SCRIPT
        script.write_text(contents.replace('/var/lib/ai-native/office/office.env', str(envfile)))
        audit.write_text('')
        env = os.environ.copy(); env.update(real)
        env.update(PATH=str(bindir)+':'+env['PATH'], TMPDIR=str(tmp), HOME=str(d),
                   OFFICE_EXEC=str(bindir/'office-exec'), OC_URL=url or 'http://127.0.0.1:'+str(server.server_port),
                   TEST_MARKER_HEX=MARK_B.hex(), TEST_AUDIT=str(audit))
        env.pop('OC_PASSWORD',None)
        if source == 'env': env['OC_PASSWORD']=marker
        p = subprocess.run(['/bin/bash','-x',str(script)],env=env,capture_output=True)
        output=p.stdout+p.stderr
        records=audit.read_text().splitlines()
        leaks = [line for line in records if line.endswith(' LEAK')]
        # Check every test-created file except the deliberate source fixture and script.
        written = []
        for path in d.rglob('*'):
            if path.is_file() and path not in (envfile, script):
                data=path.read_bytes()
                if MARK_B in data or ENCODED in data: written.append(str(path.relative_to(d)))
        clean = not leaks and MARK_B not in output and ENCODED not in output and b'SENSITIVE_RESPONSE_BODY' not in output and not written and not list(tmp.iterdir())
        return p, records, clean
    try:
        for source in ('env','file'):
            p, records, clean = run(source)
            assert p.returncode == 0 and clean, (source, p.returncode, records, p.stdout, p.stderr)
            assert Handler.bodies == [{'password':'not-the-password-0'},{'password':MARK}], Handler.bodies
            assert Handler.raw[1] == json.dumps({'password': MARK}, ensure_ascii=True).encode()
            seen = [r.split()[0] for r in records]
            for name, count in {'office-exec':5, 'curl':3, 'grep':1, 'mktemp':1, 'python3':1, 'rm':1}.items():
                assert seen.count(name) == count, (name, records)
        for statuses in ((200,200),(401,403)):
            p, _, clean = run('env', statuses); assert p.returncode != 0 and clean
        envfile.unlink(); p, _, clean = run('file'); assert p.returncode != 0 and clean
        p, _, clean = run('env',url='http://127.0.0.1:1'); assert p.returncode != 0 and clean
        p, _, clean = run('env',marker='\udcff'); assert p.returncode != 0 and clean
        # Prove monitors fire for actual argument and inherited environment leaks.
        for injection in ('python3 -c "pass" "$password"', 'export OC_PASSWORD="$password"; python3 -c "pass"'):
            mutant = SCRIPT.replace('umask 077', injection+'\numask 077', 1)
            p, records, clean = run('env', mutated=mutant)
            assert not clean and 'python3 LEAK' in records, (p.returncode, records)
        # Prove file and output checks reject deliberate secret disclosures.
        for injection in ('printf "%s" "$password" > "$TMPDIR/body"', 'printf "%s" "$password"'):
            mutant = SCRIPT.replace('umask 077', injection+'\numask 077', 1)
            p, records, clean = run('env', mutated=mutant)
            assert not clean, (p.returncode, records)
            for path in tmp.iterdir(): path.unlink()
    finally:
        server.shutdown(); server.server_close()
print('auth regression: OK (sources, exact JSON, statuses, child argv/env, files, negative tests and monitor self-tests)')
