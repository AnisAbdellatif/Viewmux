# Prints the pkg-config modules the locked pub packages and linux/ ask for. Run by check-linux-deps.sh.
import json, pathlib, re
roots = [pathlib.Path('linux')]
cfg = json.load(open('.dart_tool/package_config.json'))
for p in cfg['packages']:
    u = p['rootUri']
    if u.startswith('file://'):
        roots.append(pathlib.Path(u[7:]))
    elif not u.startswith('..'):
        continue
    else:
        roots.append((pathlib.Path('.dart_tool') / u).resolve())
pat = re.compile(r'pkg_check_modules\s*\(\s*\w+\s+(?:REQUIRED\s+)?(?:IMPORTED_TARGET\s+)?([^)]*)\)|pkg-config[^\n]*?--cflags\s+([^\n"\']*)', re.I)
out = set()
for r in roots:
    for f in list(r.glob('linux/**/CMakeLists.txt')) + list(r.glob('hook/**/*.dart')) + list(r.glob('rust/**/*.rs')) + list(r.glob('lib/**/*.dart')):
        try: t = f.read_text(errors='ignore')
        except OSError: continue
        for m in pat.finditer(t):
            out.update(re.split(r'[<>=]', x)[0] for x in (m.group(1) or m.group(2)).split() if re.match(r'[a-z][a-z0-9+_.-]*', x))
print('\n'.join(sorted(out)))
