"""Check a release build in isolation. Run before rebuilding debug."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright
from web_journey import Quiet

WEB = Path(__file__).resolve().parents[1] / 'apps/lisan/build/web'


def check():
    code = (WEB / 'main.dart.js').read_bytes()
    for marker in (b'L0.1.d1.shape', b'L0.1.d2.kasra', b'original-demo', b'ba-position-a', b'L0.1.d6.final', b'L0.1.d5.double'):
        assert marker not in code, marker
    with ThreadingHTTPServer(('127.0.0.1', 0), partial(Quiet, directory=WEB)) as server, sync_playwright() as p:
        Thread(target=server.serve_forever, daemon=True).start()
        browser = p.chromium.launch(executable_path=os.environ['CHROME_EXECUTABLE'], chromium_sandbox=True)
        page = browser.new_page(viewport={'width': 620, 'height': 1450})
        errors = []
        page.on('pageerror', lambda e: errors.append(str(e)[:160]))
        page.goto(f'http://127.0.0.1:{server.server_port}/')
        page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
        page.locator('flt-semantics').get_by_text('تأییدشده نصب نشده', exact=False).wait_for()
        for name in ('شروع درس', 'ادامه', 'مرور سررسید', 'گشت واژگان', 'کارگاه جمله', 'تمرین جبرانی', 'ادامهٔ مسیر'):
            assert page.get_by_role('button', name=name, exact=True).count() == 0, name
        page.get_by_role('button', name='کتابخانه و تاریخ واژه‌ها').press('Enter')
        page.get_by_role('button', name='باز کردن فایل').wait_for()
        assert not errors, errors
        print('Chromium', browser.version, 'release: no draft markers or lesson controls, library opened')
        browser.close()
        server.shutdown()


if __name__ == '__main__':
    check()
