"""Synthetic Chromium audio only. Never open a physical microphone."""
import os
from time import monotonic
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import sync_playwright
from web_journey import Quiet


def verify():
    root = Path(__file__).resolve().parents[1]
    portable = os.getenv('LISAN_VOICE_PORTABLE') == '1'
    handler = partial(Quiet, directory=root / ('demo' if portable else 'apps/lisan/build/web'))
    with ThreadingHTTPServer(('127.0.0.1', 0), handler) as server, sync_playwright() as p:
        Thread(target=server.serve_forever, daemon=True).start()
        url = f'http://127.0.0.1:{server.server_port}/'
        browser = p.chromium.launch(executable_path=os.environ['CHROME_EXECUTABLE'],
                                    args=['--use-fake-device-for-media-stream'],
                                    chromium_sandbox=True)
        keyboard = os.getenv('LISAN_VOICE_KEYS') == '1'
        print('Chromium synthetic input only', browser.version, 'keyboard' if keyboard else 'pointer')
        for allowed in (False, True):
            ctx = browser.new_context(viewport={'width': 520, 'height': 1200})
            ctx.grant_permissions(['microphone'] if allowed else [], origin=url)
            page = ctx.new_page()
            page.set_default_timeout(10000)
            errors = []
            page.on('pageerror', lambda e: errors.append(type(e).__name__))
            # Observe native playback, including dynamically created audio elements.
            page.add_init_script("""
                window.lisanPlayback = [];
                const originalPlay = HTMLMediaElement.prototype.play;
                HTMLMediaElement.prototype.play = function (...args) {
                    this.addEventListener('playing', () => {
                        const sample = {rate: this.playbackRate, start: performance.now()};
                        window.lisanPlayback.push(sample);
                        this.addEventListener('ended', () => {
                            sample.elapsed = performance.now() - sample.start;
                        }, {once: true});
                    }, {once: true});
                    return originalPlay.apply(this, args);
                };
            """)
            page.goto(url + ('LISAN.html' if portable else ''))
            page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
            if portable:
                ctx.set_offline(True)

            def tap(label):
                button = page.get_by_role('button', name=label, exact=True)
                if keyboard:
                    button.press('Enter')
                else:
                    button.click()

            def visible(label):
                page.locator('flt-semantics').get_by_text(label, exact=False).first.wait_for()

            tap('بازشنیدن صدا')
            tap('ضبط موقت')
            page.wait_for_timeout(600)
            if not allowed:
                visible('اجازه داده نشد')
                print('Denied permission handled')
            else:
                tap('لغو ضبط')
                tap('ضبط موقت')
                visible('در حال ضبط')
                page.wait_for_timeout(2600)
                tap('پایان ضبط')
                visible('آمادهٔ بازشنیدن')
                tap('افزایش آغاز')
                tap('کاهش پایان')
                assert not page.locator('flt-semantics').get_by_text('از 0 تا ', exact=False).count()
                times = []
                for rate in ('0.75×', '1.25×'):
                    tap(rate)
                    start = monotonic()
                    tap('پخش')
                    page.get_by_role('button', name='توقف', exact=True).wait_for()
                    visible('پخش پایان یافت')
                    times.append(round(monotonic() - start, 3))
                print('Wall times 0.75x / 1.25x (s):', times)
                observed = page.evaluate('window.lisanPlayback.filter(s => s.elapsed > 0)')
                print('Native rates and elapsed ms:', [(s['rate'], round(s['elapsed'])) for s in observed])
                assert [s['rate'] for s in observed] == [0.75, 1.25]
                assert observed[0]['elapsed'] > observed[1]['elapsed']
                assert times[0] > times[1]
                tap('1×')
                tap('ضبط دوم برای مقایسه')
                visible('در حال ضبط')
                page.wait_for_timeout(1200)
                tap('پایان ضبط')
                visible('آمادهٔ بازشنیدن')
                tap('پخش نوبتی')
                visible('پخش پایان یافت')
                tap('تکرار قطعهٔ اول')
                page.get_by_role('button', name='توقف', exact=True).wait_for()
                visible('پخش پایان یافت')
                tap('حذف ضبط‌ها')
                visible('ضبط‌های موقت پاک شدند')
                print('Cancel, capture, playback and deletion completed')
            assert not errors, errors
            ctx.close()
        server.shutdown()
        browser.close()


if __name__ == '__main__':
    verify()
