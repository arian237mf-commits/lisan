"""After flutter build web --no-web-resources-cdn, pin the static shell."""
from pathlib import Path
import hashlib
import json

root = Path(__file__).resolve().parents[1] / 'apps/lisan/build/web'
files = sorted(p.relative_to(root).as_posix() for p in root.rglob('*')
               if p.is_file() and not p.is_symlink()
               and p.name not in {'offline.js', 'flutter_service_worker.js'}
               and not p.name.endswith(('.symbols', '.map'))
               and not p.name.startswith('.'))
if not {'index.html', 'main.dart.js', 'canvaskit/canvaskit.wasm'} <= set(files):
    raise SystemExit('Incomplete local web build')
digest = hashlib.sha256()
for name in files:
    digest.update(name.encode())
    digest.update(hashlib.sha256((root/name).read_bytes()).digest())
version = digest.hexdigest()
(root / 'offline.js').write_text(
    'const files = ' + json.dumps(files) + ';\n'
    + f'const version = "{version}";\n'
    + (Path(__file__).with_name('offline.js')).read_text()
)
print(len(files), 'static files', version)
