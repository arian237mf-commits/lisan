"""Web launch regression. Run after tools/build_web.sh debug with Chromium."""
import os
import shutil
import tempfile
import unittest
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright
from web_journey import Quiet

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / 'apps/lisan/build/web'
DEMO = ROOT / 'demo/LISAN.html'


class Launch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.driver = sync_playwright().start()
        cls.browser = cls.driver.chromium.launch(
            executable_path=os.environ['CHROME_EXECUTABLE'], chromium_sandbox=True)
        cls.folder = tempfile.TemporaryDirectory()
        (Path(cls.folder.name) / 'lisan').symlink_to(WEB, target_is_directory=True)
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), partial(Quiet, directory=cls.folder.name))
        Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.url = f'http://127.0.0.1:{cls.server.server_port}/lisan/'

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.folder.cleanup()
        cls.browser.close()
        cls.driver.stop()

    def setUp(self):
        self.page = self.browser.new_page(viewport={'width': 390, 'height': 890})
        self.addCleanup(self.page.context.close)
        self.page.set_default_timeout(int(os.getenv('LISAN_START_TIMEOUT', '20000')))
        self.errors = []
        self.page.on('pageerror', lambda e: self.errors.append(str(e)[:140]))
        self.page.on('requestfailed', lambda r: self.errors.append(r.url[:115]))
        self.page.on('response', lambda r: self.errors.append(f'{r.status} {r.url[:115]}')
                     if r.status >= 400 else None)

    def lesson(self, url):
        p = self.page
        p.goto(url)
        try:
            p.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
            p.get_by_role('heading', name='امروز').wait_for()
            p.get_by_role('button', name='شروع درس', exact=True).click()
            p.get_by_role('button', name='بِ', exact=True).click()
            p.locator('flt-semantics').get_by_text('حرف را درست', exact=False).wait_for()
            self.assertEqual(p.locator('#boot:visible').count(), 0)
        finally:
            if self.errors:
                print('resource diagnostics', self.errors[:6], flush=True)
        self.assertEqual(self.errors, [])

    def test_portable(self):
        # Only the one HTML file is present, in a directory with a non-ASCII name.
        location = Path(self.folder.name) / 'لسان نسخه آزمایشی.html'
        shutil.copyfile(Path(os.getenv('LISAN_PORTABLE', DEMO)), location)
        self.page.context.set_offline(True)
        self.lesson(location.as_uri())
        self.resume_offline()

    def test_portable_http(self):
        # A managed browser may prohibit file:// but allow a local HTTP server.
        location = Path(self.folder.name) / 'LISAN.html'
        shutil.copyfile(Path(os.getenv('LISAN_PORTABLE', DEMO)), location)
        requests = []
        self.page.on('request', lambda r: requests.append(r.url[:120])
                     if r.url.startswith(('http:', 'https:')) else None)
        url = f'http://127.0.0.1:{self.server.server_port}/LISAN.html'
        self.lesson(url)
        self.assertEqual(requests, [url])

    def test_subpath(self):
        self.lesson(self.url)
        self.page.wait_for_function("navigator.serviceWorker.controller?.state==='activated'")
        self.resume_offline()

    def resume_offline(self):
        self.page.context.set_offline(True)
        self.page.reload()
        self.page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
        self.page.locator('flt-semantics').get_by_text('حرف را درست', exact=False).wait_for()
        self.assertEqual(self.errors, [])

    def test_failed_bootstrap(self):
        self.page.route('**/flutter_bootstrap.js', lambda route: route.abort(), times=1)
        self.page.goto(self.url)
        self.page.get_by_role('button', name='تلاش دوباره').click()
        self.page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
        self.page.get_by_role('heading', name='امروز').wait_for()
        self.assertEqual(self.page.locator('#boot:visible').count(), 0)

    def test_open_folder_without_server(self):
        self.page.goto((WEB / 'index.html').as_uri())
        self.page.get_by_text('LISAN.html', exact=False).first.wait_for()


if __name__ == '__main__':
    unittest.main(verbosity=2)
