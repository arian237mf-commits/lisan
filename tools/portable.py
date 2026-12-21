"""Package the existing Flutter debug build into a file://-capable HTML demo."""
import base64
import gzip
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / 'apps/lisan/build/web'


def build():
    template = (WEB / 'index.html').read_text()
    before, body = template.split('<!-- LISAN_START -->')
    _, after = body.split('<!-- LISAN_END -->')
    before = re.sub(r' *<link [^>]+>\n', '', before)
    icon = base64.b64encode((WEB / 'favicon.png').read_bytes()).decode()
    before = before.replace('</head>', f'<link rel="icon" href="data:image/png;base64,{icon}"></head>')
    entries = ['flutter_bootstrap.js', 'main.dart.js', 'canvaskit/canvaskit.js',
               'canvaskit/canvaskit.wasm']
    entries += sorted(p.relative_to(WEB).as_posix() for p in (WEB / 'assets').rglob('*')
                      if p.is_file() and not p.is_symlink())
    if 'assets/NOTICES' not in entries or 'assets/FontManifest.json' not in entries:
        raise ValueError('Incomplete web assets')
    archive = {}
    for path in entries:
        raw = (WEB / path).read_bytes()
        if path == 'flutter_bootstrap.js' and b'lisanPortable' not in raw:
            raise ValueError('Run tools/build_web.sh debug before packaging')
        archive[path] = base64.b64encode(gzip.compress(raw, compresslevel=6, mtime=0)).decode()
    data = json.dumps(archive, separators=(',', ':')).replace('<', r'\u003c')
    launcher = Path(__file__).with_suffix('.js').read_text()
    target = ROOT / 'demo/LISAN.html'
    target.parent.mkdir(exist_ok=True)
    html = (before + '<script id="bundle" type="application/json">' + data +
            '</script>\n<script>\n' + launcher + '\n</script>\n' + after)
    target.write_text(html, encoding='utf-8')
    print(target.relative_to(ROOT), target.stat().st_size, 'bytes,', len(entries), 'embedded resources')


if __name__ == '__main__':
    build()
