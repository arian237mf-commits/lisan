"""Run against a freshly built debug shell. Requires Playwright and Chromium."""
import os
import zipfile
from datetime import datetime, timezone
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright


class Quiet(SimpleHTTPRequestHandler):
    def log_message(self, *_):
        pass


def journey():
    folder = Path(__file__).resolve().parents[1] / 'apps/lisan/build/web'
    assert (folder / 'offline.js').is_file()
    handler = partial(Quiet, directory=folder)
    with ThreadingHTTPServer(('127.0.0.1', 0), handler) as server, sync_playwright() as p:
        Thread(target=server.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{server.server_port}/'
        browser = p.chromium.launch(executable_path=os.environ.get('CHROME_EXECUTABLE'),
                                    chromium_sandbox=True)
        context = browser.new_context(viewport={'width': 440, 'height': 1320})
        external = []
        errors = []
        context.on('request', lambda r: external.append(r.resource_type)
                   if r.url.startswith('http') and not r.url.startswith(url) else None)
        print('Chromium', browser.version)

        def launch(day):
            page = context.new_page()
            page.set_default_timeout(15000)
            page.on('pageerror', lambda e: errors.append(type(e).__name__))
            page.clock.set_fixed_time(datetime(2026, 2, day, 10, tzinfo=timezone.utc))
            page.goto(url)
            page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
            page.get_by_role('heading', name='امروز').wait_for()
            return page

        page = launch(1)
        page.wait_for_function("navigator.serviceWorker.controller?.state === 'activated'")
        if os.getenv('LISAN_CAPTURE'):
            page.screenshot(path=os.environ['LISAN_CAPTURE'])
        context.set_offline(True)
        server.shutdown()
        print('Shell installed. Server stopped and browser offline.')

        def tap(name):
            button = page.get_by_role('button', name=name, exact=True)
            if button.bounding_box()['y'] > 1240:
                page.mouse.move(180, 640)
                page.mouse.wheel(0, 480)
                page.wait_for_timeout(500)
            button.click()

        tap('شروع درس')
        tap('بِ')
        page.locator('flt-semantics').get_by_text('حرف را درست', exact=False).wait_for()
        page.close()
        page = launch(1)
        page.locator('flt-semantics').get_by_text('حرف را درست', exact=False).wait_for()
        print('Feedback restored offline in new tab.')
        page.close()
        page = launch(2)
        tap('مرور سررسید')
        page.locator('flt-semantics').get_by_text('نقطهٔ ب', exact=False).wait_for()
        tap('راهنما')
        page.locator('flt-semantics').get_by_text('اول نقطه', exact=False).wait_for()
        page.close()
        page = launch(2)
        page.locator('flt-semantics').get_by_text('اول نقطه', exact=False).wait_for()
        tap('بَ')
        page.locator('flt-semantics').get_by_text('نقطه پایین', exact=False).wait_for()
        tap('انتقال و بازیابی')
        with page.expect_download() as export:
            tap('خروجی ZIP')
        with zipfile.ZipFile(export.value.path()) as backup:
            assert backup.testzip() is None
            assert 'manifest.json' in backup.namelist()
            assert len(backup.read('events.jsonl').splitlines()) >= 5
            assert not any(n.startswith('audio/') for n in backup.namelist())
        print('Offline ZIP export verified independently.')
        assert not external and not errors, (external, errors)
        print('Next-day review, restored hint, assisted feedback. No external requests or page errors.')
        browser.close()


if __name__ == '__main__':
    journey()
