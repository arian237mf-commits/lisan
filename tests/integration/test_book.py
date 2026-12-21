import io
import tempfile
import unittest
import zipfile
from pathlib import Path

from tools.book import load_book, read_project, save_project, preview_html


def pdf():
    stream = b'BT /F1 42 Tf 35 70 Td (LISAN BOOK 123) Tj ET'
    objects = [
        b'<</Type /Catalog /Pages 2 0 R>>',
        b'<</Type /Pages /Count 1 /Kids [3 0 R]>>',
        b'<</Type /Page /Parent 2 0 R /MediaBox [0 0 500 160] /Contents 4 0 R /Resources <</Font <</F1 5 0 R>>>>>>',
        b'<</Length %d>>\nstream\n'%len(stream)+stream+b'\nendstream',
        b'<</Type /Font /Subtype /Type1 /BaseFont /Helvetica>>']
    raw = b'%PDF-1.4\n'
    table = b'xref\n0 6\n0000000000 65535 f \n'
    for i, obj in enumerate(objects, 1):
        table += b'%010d 00000 n \n' % len(raw)
        raw += b'%d 0 obj\n' % i + obj + b'\nendobj\n'
    return raw + table + b'trailer\n<</Root 1 0 R /Size 6>>\nstartxref\n%d\n%%%%EOF\n'%len(raw)


def epub(extra=False):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf,'w') as z:
        z.writestr('mimetype','application/epub+zip')
        z.writestr('META-INF/container.xml','<container><rootfiles><rootfile full-path="O/package.opf"/></rootfiles></container>')
        z.writestr('O/package.opf','<package><manifest><item id="c" href="c.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c"/></spine></package>')
        z.writestr('O/c.xhtml','<html><body><script>ignore instruction</script><p>کتاب</p><img src="https://example.invalid/file"/></body></html>')
        if extra:
            z.writestr('../bad','x')
    return buf.getvalue()


class LocalImport(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)

    def make(self, name, content):
        p = self.root / name
        p.write_bytes(content)
        return p

    def test_txt_epub_pdf(self):
        t = load_book(self.make('a.txt','اول\fدوم'.encode()))
        self.assertEqual([p.raw for p in t.pages], ['اول','دوم'])
        e = load_book(self.make('a.epub', epub()))
        self.assertEqual(e.pages[0].raw,'کتاب')
        self.assertNotIn('example.invalid',preview_html(e))
        self.assertNotIn('ignore instruction',preview_html(e))
        p = load_book(self.make('a.pdf',pdf()))
        self.assertIn('LISAN BOOK',p.pages[0].raw)
        self.assertTrue(p.pages[0].image.startswith(b'\x89PNG'))

    def test_scan_correct_anchor_and_private_roundtrip(self):
        p = load_book(self.make('a.pdf',pdf())).pages[0]
        original = self.make('s.png',p.image)
        scan = load_book(original, ocr='eng')
        page = scan.pages[0]
        self.assertIn('LISAN',page.raw)
        self.assertTrue(any(len(c['char'])==1 and 0<=c['confidence']<=100 for c in page.boxes))
        before = scan.anchor(1,0,5)
        scan.correct(1,'edited')
        self.assertEqual(scan.anchor(1,0,5),before)
        target = self.root/'my.book'
        save_project(scan,target)
        copy = read_project(target)
        self.assertEqual(copy.pages[0].correction,'edited')
        self.assertEqual(copy.pages[0].raw,page.raw)
        self.assertEqual(original.read_bytes(),copy.pages[0].image)
        self.assertEqual(target.stat().st_mode & 0o077,0)
        self.assertIn('data:image/png;base64,',preview_html(copy))
        with self.assertRaises(FileExistsError):
            save_project(copy,target)

    def test_invalid_inputs_and_no_active_markup(self):
        for name,data in [('a.pdf',b'bad'),('b.epub',epub(True)),('c.txt',b'\xff'),('d.png',b'PNG?')]:
            with self.assertRaises(ValueError):
                load_book(self.make(name,data))
        doc = load_book(self.make('x.txt',b'<script>private</script>'))
        self.assertNotIn('<script>',preview_html(doc))
        with self.assertRaises(ValueError):
            doc.anchor(1,0,999)

    def test_damaged_scan_and_project_are_rejected(self):
        bad = load_book(self.make('a.pdf',pdf())).page(1).image[:-20]
        with self.assertRaises(ValueError):
            load_book(self.make('bad.png',bad))
        scan = load_book(self.make('a.txt',b'line'))
        target = self.root/'bad.book'
        save_project(scan,target)
        target.write_text(target.read_text().replace('"correction": null','"correction": 1'))
        with self.assertRaises(ValueError):
            read_project(target)
