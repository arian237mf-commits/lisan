"""Offline single-file regression using disposable IndexedDB profiles and test ZIPs."""
import json
import os
import tempfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
DEMO = ROOT / 'demo/LISAN.html'


def session():
    with tempfile.TemporaryDirectory() as tmp, sync_playwright() as driver:
        browser = driver.chromium.launch(
            executable_path=os.environ['CHROME_EXECUTABLE'], chromium_sandbox=True)
        errors = []
        print('Offline file, Chromium', browser.version)

        def fresh(day=1):
            p = browser.new_page(viewport={'width': 510, 'height': 1200})
            p.set_default_timeout(14000)
            p.on('pageerror', lambda e: errors.append(str(e)[:140]))
            p.on('requestfailed', lambda r: errors.append(r.url[:100]))
            p.on('request', lambda r: errors.append(r.url[:100])
                 if r.url.startswith(('http:', 'https:')) else None)
            p.context.set_offline(True)
            p.clock.set_fixed_time(datetime(2026, 2, day, 10, tzinfo=timezone.utc))
            p.goto(DEMO.as_uri())
            p.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
            p.get_by_role('button', name='شروع درس', exact=True).wait_for()
            return p

        def visible(text):
            try:
                page.locator('flt-semantics').get_by_text(text, exact=False).first.wait_for()
            except Exception:
                print(page.locator('body').aria_snapshot()[:1500])
                raise

        def tap(label):
            if os.environ.get('LISAN_UI_LOG'):
                print(label)
            button = page.get_by_role('button', name=label, exact=True)
            button.click()

        def capture(name):
            if folder := os.environ.get('LISAN_SCREENSHOTS'):
                page.wait_for_timeout(550)
                page.screenshot(path=str(Path(folder) / f'script-{name}.png'))

        def restore(file):
            tap('انتقال و بازیابی')
            with page.expect_file_chooser() as picker:
                tap('بررسی پشتیبان')
            picker.value.set_files(file)
            with page.expect_download() as rollback:
                tap('ذخیرهٔ پشتیبان')
            with zipfile.ZipFile(rollback.value.path()) as backup:
                assert backup.testzip() is None
                assert not backup.read('events.jsonl').strip()
            tap('جایگزینی')
            visible('بازیابی انجام شد')

        page = fresh()
        restore(ROOT / 'tests/fixtures/v4-start.zip')
        tap('انتقال و بازیابی')
        capture('start')
        tap('شروع درس')
        visible('نقطهٔ ب')
        capture('practice')
        tap('بَ')
        visible('نقطه پایین')
        tap('بعدی')
        visible('جای نقطه')
        tap('مکث')
        tap('ادامه')
        tap('ب')
        visible('یک نقطه زیر بدنه پیدا کردی')
        tap('بعدی')
        for choice in ['بِ', 'نمی‌دانم', 'ت', 'دو نقطه بالا']:
            visible('آشنایی با نشانه')
            tap('آماده‌ام')
            tap(choice)
            if choice != 'دو نقطه بالا':
                tap('بعدی')
                page.get_by_role('button', name='بعدی', exact=True).wait_for(state='detached')
        tap('پایان جلسه')
        visible('۶ فعالیت دیداری')
        for count in ['مستقل  ۲', 'با کمک درخواستی  ۰', 'تمرین مرتبط  ۲', 'پس از اصلاح  ۰', 'ناموفق  ۱', 'سنجیده‌نشده  ۱']:
            visible(count)
        visible('نزدیک‌ترین مرور')
        capture('end')
        print('Six activities, pause/resume, independent 2, related 2, requested help 0, failed 1, unknown 1')
        tap('انتقال و بازیابی')
        with page.expect_download() as export:
            tap('خروجی ZIP')
        target = Path(tmp) / 'session.zip'
        export.value.save_as(target)
        with zipfile.ZipFile(target) as z:
            events = [json.loads(s) for s in z.read('events.jsonl').splitlines()]
            assert sum(e['kind'] == 'attempt' for e in events) == 6
            assert events[-1]['phase'] == 'completed'
            assert len({e['item'][0] for e in events if e['item']}) == 6
        page.context.close()

        page = fresh(2)
        restore(target)
        visible('۶ فعالیت دیداری')
        visible('۳ مرور سررسید')
        for label, count in [('بَ', '۲'), ('بِ', '۱'), ('تَ', None)]:
            tap('مرور سررسید')
            tap(label)
            tap('پایان مرور')
            page.get_by_role('button', name='پایان مرور', exact=True).wait_for(state='detached')
            if count:
                visible(count + ' مرور سررسید')
        visible('نزدیک‌ترین مرور')
        assert page.get_by_role('button', name='مرور سررسید', exact=True).count() == 0
        print('Fresh profile ZIP restore and next day reviews 3 -> 2 -> 1 -> 0')
        page.context.close()

        page = fresh()
        restore(ROOT / 'tests/fixtures/starter-78b6624.zip')
        visible('حرف را درست پیدا کردی')
        tap('بعدی')
        visible('جای نقطه')
        print('Actual starter-v1 ZIP from 78b6624 restored feedback and advanced')
        page.context.close()
        for kind, label in [('hint', 'اول نقطه'), ('partial','حرف را درست'),
                            ('summary', '۶ فعالیت دیداری'), ('review','اول نقطه')]:
            page = fresh(2)
            restore(ROOT / f'tests/fixtures/v4-{kind}.zip')
            visible(label)
            if kind == 'review':
                visible('مرور یک فعالیت')
                tap('بَ')
                tap('پایان مرور')
                visible('۶ فعالیت دیداری')
            if kind == 'summary':
                tap('ادامهٔ مسیر')
                visible('آشنایی با نشانه')
            page.context.close()
            print('126be13 ZIP restored:', kind)
        assert not errors, errors[:5]
        browser.close()


if __name__ == '__main__':
    session()
