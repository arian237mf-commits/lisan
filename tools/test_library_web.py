"""Local test only, using disposable text. No real private books are opened."""
import json
import os
import tempfile
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright
from web_journey import Quiet
from book import load_book, save_project


def verify(folder):
    src = folder / 'test.txt'
    src.write_text('LISAN test\fnext page')
    book = load_book(src)
    project = folder / 'test.book'
    save_project(book, project)
    web = Path(__file__).resolve().parents[1] / 'apps/lisan/build/web'
    handler = partial(Quiet, directory=web)
    with ThreadingHTTPServer(('127.0.0.1', 0), handler) as server, sync_playwright() as p:
        Thread(target=server.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{server.server_port}/'
        browser = p.chromium.launch(executable_path=os.environ['CHROME_EXECUTABLE'], chromium_sandbox=True)
        page = browser.new_page(viewport={'width': 750, 'height': 1500})
        page.set_default_timeout(12000)
        problems = []
        page.on('request', lambda r: problems.append(r.resource_type)
                if r.url.startswith('http') and not r.url.startswith(url) else None)
        page.on('pageerror', lambda e: problems.append(type(e).__name__))
        page.goto(url)
        page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
        page.wait_for_function("navigator.serviceWorker.controller?.state === 'activated'")
        server.shutdown()
        page.context.set_offline(True)

        def press(label):
            page.get_by_role('button', name=label).first.press('Enter')

        press('کتابخانه و تاریخ واژه‌ها')
        with page.expect_file_chooser() as fc:
            press('باز کردن فایل')
        fc.value.set_files(project)
        if os.getenv('LISAN_UI_LOG'):
            page.wait_for_timeout(1300)
            print(page.locator('body').aria_snapshot()[:1300],flush=True)
        press('test.book')
        press('صفحهٔ بعد')
        press('نشانک صفحه')
        page.locator('flt-semantics').get_by_text('نشانک در دفتر',exact=False).first.wait_for()
        press('برگشتن')
        with page.expect_download() as download:
            press('صدور یادداشت و ارجاع')
        note = json.loads(download.value.path().read_bytes())['annotations'][0]
        assert note['kind'] == 'bookmark'
        assert note['ref']['edition'] == book.edition
        assert note['ref']['page'] == 2 and note['ref']['quote'] == 'next page'
        assert not problems, problems
        print('Offline Chromium', browser.version, 'opened local .book, exported page 2 bookmark with matching edition.')
        browser.close()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as folder:
        verify(Path(folder))
