"""Offline, non-destructive book preparation. No external links are resolved."""
import argparse
import base64
import hashlib
import html
import io
import json
import os
import re
import shutil
import zlib
import subprocess
import tempfile
import zipfile
from dataclasses import dataclass, field
from pathlib import Path, PurePosixPath
from xml.etree import ElementTree as ET

MAX = 32 * 1024**2
PNG = b'\x89PNG\r\n\x1a\n'


def require(condition):
    if not condition:
        raise ValueError('Invalid, oversized or unsupported input')


def read_file(path, limit=MAX):
    require(path.is_file() and not path.is_symlink())
    with path.open('rb') as f:
        data = f.read(limit + 1)
    require(0 < len(data) <= limit)
    return data


def run(*args):
    if args[0] in {'pdftoppm','pdfinfo'}:
        # Use the same Poppler installation for extraction and rasterization.
        base = shutil.which('pdftotext')
        if base:
            sibling = Path(base).with_name(args[0] + Path(base).suffix)
            if sibling.is_file():
                args = (str(sibling), *args[1:])
    with tempfile.TemporaryFile() as out:
        subprocess.run(args, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.DEVNULL,
                       timeout=45, check=True, env={**os.environ, 'LC_ALL': 'C'})
        require(out.tell() <= MAX)
        out.seek(0)
        return out.read()


@dataclass
class Page:
    raw: str
    image: bytes = b''
    boxes: list = field(default_factory=list)
    correction: str | None = None


@dataclass
class Book:
    edition: str
    pages: list

    def page(self, n):
        require(1 <= n <= len(self.pages))
        return self.pages[n-1]

    def correct(self, n, text):
        require(isinstance(text, str) and len(text) < MAX)
        self.page(n).correction = text

    def anchor(self, n, start, end):
        text = self.page(n).raw
        require(0 <= start < end <= len(text))
        return dict(edition=self.edition, page=n, start=start, end=end,
                    before=text[max(0,start-24):start], quote=text[start:end],
                    after=text[end:end+24])


def safe_path(name):
    require(name and not name.startswith('/') and not any(c in name for c in ':\\%?#')
            and '..' not in PurePosixPath(name).parts)
    return name


def epub_pages(raw):
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        names = z.namelist()
        require(len(names) == len(set(names)) <= 1024)
        require(sum(f.file_size for f in z.infolist()) <= MAX)
        for f in z.infolist():
            safe_path(f.filename)
            require(f.compress_type in (0, 8) and not f.flag_bits & 1)
        require(z.read('mimetype') == b'application/epub+zip')

        def xml(name):
            text = z.read(safe_path(name)).decode('utf-8-sig')
            require('<!ENTITY' not in text and '<!DOCTYPE' not in text.replace('<!DOCTYPE html>',''))
            return ET.fromstring(text)

        opf = xml('META-INF/container.xml').find('.//{*}rootfile')
        require(opf is not None)
        name = opf.attrib['full-path']
        root = xml(name)
        items = {i.attrib['id']: i.attrib['href'] for i in root.findall('.//{*}manifest/{*}item')
                 if i.get('media-type') == 'application/xhtml+xml'}
        spine = root.findall('.//{*}spine/{*}itemref')
        require(0 < len(spine) <= 512)
        seen = set()
        for ref in spine:
            part = safe_path(items[ref.attrib['idref']])
            require(part not in seen)
            seen.add(part)
            body = xml(str(PurePosixPath(name).parent / part)).find('.//{*}body')
            require(body is not None)
            for node in body.iter():
                for child in list(node):
                    if child.tag.split('}')[-1].lower() in {'script','style','iframe','object','svg'}:
                        node.remove(child)
            for node in body.iter():
                if node.tag.split('}')[-1].lower() in {'p','br','div','li','h1','h2','h3'}:
                    node.tail = ' ' + (node.tail or '')
            yield Page(' '.join(''.join(body.itertext()).split()))


def recognize(path, language):
    require(re.fullmatch('[a-z]{3}(?:[+][a-z]{3}){0,2}', language))
    raw = run('tesseract',str(path),'stdout','-l',language,'--psm','6',
              '-c','hocr_char_boxes=1','-c','tessedit_create_hocr=1')
    root = ET.fromstring(raw)
    lines, boxes = [], []
    for line in root.iter():
        if line.get('class') != 'ocr_line':
            continue
        words = []
        for word in line.iter():
            if word.get('class') != 'ocrx_word':
                continue
            chars = []
            for c in word.iter():
                if c.get('class') != 'ocrx_cinfo':
                    continue
                m = re.search(r'x_bboxes (\d+ \d+ \d+ \d+); x_conf ([.\d]+)',c.get('title',''))
                require(m and c.text)
                chars.append(c.text)
                boxes.append(dict(char=c.text, box=list(map(int,m[1].split())),confidence=float(m[2])))
            words.append(''.join(chars))
        lines.append(' '.join(words))
    require(boxes)
    return '\n'.join(lines),boxes


def validate_png(image):
    require(image.startswith(PNG) and image[12:16] == b'IHDR')
    pixels = int.from_bytes(image[16:20],'big') * int.from_bytes(image[20:24],'big')
    require(0 < pixels <= 16000000)
    cursor = 8
    has_data = False
    while cursor + 12 <= len(image):
        size = int.from_bytes(image[cursor:cursor+4],'big')
        kind = image[cursor+4:cursor+8]
        end = cursor + 8 + size
        require(end+4 <= len(image))
        require(zlib.crc32(image[cursor+4:end]) == int.from_bytes(image[end:end+4],'big'))
        if kind == b'IDAT' and size:
            has_data = True
        if kind == b'IEND':
            require(size == 0 and has_data and end+4 == len(image))
            return
        cursor = end + 4
    raise ValueError('Truncated PNG')


def raster(path, lang, text=''):
    image = read_file(path)
    validate_png(image)
    boxes = []
    if lang and not text.strip():
        text,boxes = recognize(path,lang)
    return Page(text,image,boxes)


def document(raw, suffix, lang):
    if suffix == '.txt':
        data = raw.decode('utf-8-sig')
        require('\0' not in data and data.count('\f') < 512)
        for text in data.split('\f'):
            yield Page(text)
    elif suffix == '.epub':
        yield from epub_pages(raw)
    else:
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp)/('input'+suffix)
            src.write_bytes(raw)
            if suffix == '.png':
                yield raster(src,lang)
                return
            require(suffix == '.pdf' and raw.startswith(b'%PDF-'))
            info = run('pdfinfo',str(src))
            pages = re.search(rb'Pages:\s+(\d+)',info)
            require(pages and 0 < int(pages[1]) <= 512)
            for i in range(1,int(pages[1])+1):
                select = ['-f',str(i),'-l',str(i)]
                text = run('pdftotext',*select,'-enc','UTF-8',str(src),'-').decode().rstrip('\f')
                dst = Path(tmp)/'page'
                run('pdftoppm',*select,'-scale-to','1600','-singlefile','-png',str(src),str(dst))
                yield raster(dst.with_suffix('.png'),lang,text)


def load_book(path, ocr=None):
    raw = read_file(path)
    pages, total = [], 0
    try:
        for page in document(raw,path.suffix.lower(),ocr):
            total += len(page.image) + len(page.raw.encode()) + len(json.dumps(page.boxes))
            require(total <= MAX)
            pages.append(page)
        require(pages)
        return Book(hashlib.sha256(raw).hexdigest(),pages)
    except (ET.ParseError, zipfile.BadZipFile, KeyError, subprocess.SubprocessError,
            UnicodeError, OSError, RuntimeError, zlib.error) as error:
        raise ValueError('Cannot read local document or OCR language') from error


def private_write(path, raw):
    require(len(raw) <= 2*MAX)
    fd = os.open(path,os.O_CREAT|os.O_WRONLY|os.O_EXCL,0o600)
    try:
        with os.fdopen(fd,'wb') as f:
            f.write(raw)
    except BaseException:
        path.unlink(missing_ok=True)
        raise


def save_project(book, target):
    data = {'version':1, 'edition':book.edition,
            'pages':[{**vars(p),'image':base64.b64encode(p.image).decode()} for p in book.pages]}
    private_write(target,json.dumps(data,ensure_ascii=False).encode())


def read_project(path):
    data = json.loads(read_file(path,2*MAX))
    require(data['version']==1 and re.fullmatch('[0-9a-f]{64}',data['edition']))
    require(0<len(data['pages'])<=512)
    pages=[]
    for row in data['pages']:
        image=base64.b64decode(row['image'],validate=True)
        if image:
            validate_png(image)
        require(row['correction'] is None or isinstance(row['correction'], str))
        require(isinstance(row['raw'],str) and isinstance(row['boxes'],list))
        pages.append(Page(row['raw'],image,row['boxes'],row['correction']))
    return Book(data['edition'],pages)


def preview_html(book):
    parts = ['''<!DOCTYPE html><html lang="fa" dir="rtl"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
<title>پیش‌نمایش محلی</title><style>body{max-width:72rem;margin:auto;font:18px/2 sans-serif}
article{display:grid;grid-template-columns:repeat(auto-fit,minmax(18rem,1fr));gap:1em}
pre{white-space:pre-wrap;overflow-wrap:anywhere}img{width:100%}</style>''']
    for n,p in enumerate(book.pages,1):
        parts.append(f'<h2>صفحهٔ {n}</h2><article>')
        if p.image:
            parts.append('<img alt="تصویر صفحه" src="data:image/png;base64,'+base64.b64encode(p.image).decode()+'">')
        parts.append('<section><pre dir="auto">'+html.escape(p.raw)+'</pre>')
        if p.correction is not None:
            parts.append('<h3>اصلاح شخصی</h3><pre dir="auto">'+html.escape(p.correction)+'</pre>')
        if p.boxes:
            parts.append('<details><summary>اطمینان تشخیص نویسه</summary>')
            for c in p.boxes:
                parts.append(f'{html.escape(c["char"])} ({float(c["confidence"]):.1f}) ')
            parts.append('</details>')
        parts.append('</section></article>')
    return ''.join(parts)+'</html>'


def main():
    parser = argparse.ArgumentParser(description='Prepare private LISAN books locally')
    parser.add_argument('source',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('--ocr',help='Tesseract language code, e.g. ara+fas')
    parser.add_argument('--correct',type=int,metavar='PAGE',help='Read correction from stdin')
    parser.add_argument('--preview',action='store_true')
    args=parser.parse_args()
    try:
        book=(read_project(args.source) if args.source.suffix=='.book'
              else load_book(args.source,args.ocr))
        if args.correct is not None:
            import sys
            book.correct(args.correct,sys.stdin.read(MAX))
        if args.preview:
            private_write(args.output,preview_html(book).encode())
        else:
            save_project(book,args.output)
    except (OSError,ValueError,TypeError,KeyError,AttributeError,RecursionError):
        parser.error('ورودی، ابزار محلی، زبان یا مسیر خروجی را بررسی کن. فایل تازه انتخاب کن.')


if __name__=='__main__':
    main()
