# Checks the compiled program as if it were on another computer:   python packaging/other_computer.py WORK_FOLDER
#  1. a copy in a folder with an accented name, while the original is hidden;
#  2. a copy where the names of the folders of this computer, kept in the libraries by the compilation, are changed into names
#     that do not exist. PlaneHVEM is compiled again on them, because it belongs to the libraries it was compiled with.
import json, os, shutil, stat, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__)); program = os.path.join(here, 'build', 'PlaneHVEM'); work = os.path.abspath(sys.argv[1])
clean = {k: v for k, v in os.environ.items() if not k.startswith('JULIA')}

def new_copy(name):
    copy = os.path.join(work, name)
    def writable(f, path, _): os.chmod(path, stat.S_IWRITE); f(path)             # some files are read-only
    if os.path.exists(copy): shutil.rmtree(copy, onexc=writable)
    return shutil.copytree(program, copy)

def files(folder):
    return {os.path.join(b, f): os.path.getsize(os.path.join(b, f)) for b, _, fs in os.walk(folder) for f in fs}

def check(copy):
    test = os.path.join(copy, 'prova è'); os.makedirs(test); ok = True
    p = json.load(open(os.path.join(copy, 'share', 'PlaneHVEM', 'data', 'tapered_e.json'), encoding='utf-8')); p.pop('default_mesh')
    p['mesh'] = [dict(name=e, type='gmsh', size=3, elements=e) for e in ('polygons', 'quadrilaterals', 'triangles')]
    json.dump(p, open(os.path.join(test, 'free.json'), 'w')); before = files(os.path.join(copy, 'share'))
    for args in (['free.json', '--mesh=all', '--type=buckling'], ['examples'], ['scripts', '--light']):
        r = subprocess.run([os.path.join(copy, 'bin', 'PlaneHVEM-terminal.exe')] + args, cwd=test, env=clean, capture_output=True)
        print('  ', args, 'exit', r.returncode); ok &= r.returncode == 0
        if r.returncode: print((r.stdout + r.stderr).decode('utf-8', 'replace')[-1500:])
    new = [f for f, t in files(os.path.join(copy, 'share')).items() if before.get(f) != t and not f.endswith('_usage.toml')]
    if new: print('   the program compiled or wrote:', new[:5])
    return ok and not new

print('1. other folder'); hidden = program + '_hidden'; copy = new_copy('Nicolò'); os.rename(program, hidden)
try: first = check(copy)
finally: os.rename(hidden, program)

print('2. names of this computer removed'); copy = new_copy('names')
image = os.path.join(copy, 'lib', 'julia', 'sys.dll'); data = open(image, 'rb').read(); n = 0
home = os.path.expanduser('~'); depots = [d for d in os.environ.get('JULIA_DEPOT_PATH', '').split(';') if d] + [os.path.join(home, '.julia')]
for f in {os.path.normpath(d) for d in depots + [os.path.dirname(here)]}:
    for s in {f, f.replace('\\', '/')}:
        n += data.count(s.encode()); data = data.replace(s.encode(), (s[:-1] + '~').encode())
open(image, 'wb').write(data); print('  ', n, 'names')
subprocess.run(['julia', os.path.join(here, 'build.jl'), '--update', '--to=' + copy], check=True, capture_output=True)
second = check(copy)
print('passed' if first and second else 'FAILED'); sys.exit(0 if first and second else 1)
