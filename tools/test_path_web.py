"""Run a real six-day offline path against the newly packaged file."""
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

DEMO = Path(__file__).resolve().parents[1] / 'demo/LISAN.html'
ANSWERS = [
    ['بَ', 'ب', 'بی‌حرکت', 'خط بالای اضافه'],
    ['بِ', 'بُ', 'تَ', 'دو نقطه بالا', ('ب', 'ت')],
    ['مت', 'بلم', 'مَا', ('بَ', 'ا')],
    ['بس', 'نم', 'بَسْ', 'مَنْ'],
    ['بَّ', 'سَا', 'ن', 'نَّ'],
    ['لِبْ', ('نُ', 'سْ'), 'کسرهٔ سین به فتحه', 'سَنَّا'],
]
DIGITS = '۰۱۲۳۴۵۶۷۸۹'


@contextmanager
def offline(width=1200, day=1):
    with sync_playwright() as driver:
        browser = driver.chromium.launch(executable_path=os.environ['CHROME_EXECUTABLE'], chromium_sandbox=True)
        page = browser.new_page(viewport={'width': width, 'height': 1110})
        errors = []
        page.set_default_timeout(15000)
        page.on('pageerror', lambda e: errors.append(str(e)[:160]))
        page.on('requestfailed', lambda r: errors.append(r.url[:100]))
        page.on('request', lambda r: errors.append(r.url[:100]) if r.url.startswith('http') else None)
        page.context.set_offline(True)
        print('Offline file, Chromium', browser.version)
        try:
            launch(page, day)
            yield page
            assert not errors, errors[:3]
        except Exception:
            print(page.locator('body').aria_snapshot()[:1500])
            raise
        finally:
            browser.close()


def launch(page, day):
    page.clock.set_fixed_time(datetime(2026, 3, 1, 10, tzinfo=timezone.utc) + timedelta(days=day-1))
    page.goto(DEMO.as_uri())
    page.locator('flt-semantics-placeholder').evaluate('e=>e.click()')
    page.get_by_role('heading', name='امروز').wait_for()


def visible(page, text):
    page.locator('flt-semantics').get_by_text(text, exact=False).first.wait_for()


def tap(page, label, keyboard=False):
    if os.environ.get('LISAN_UI_LOG'):
        print(label, flush=True)
    b = page.get_by_role('button', name=label, exact=True)
    b.wait_for()
    if keyboard:
        b.press('Enter')
    else:
        for _ in range(6):
            rect = b.bounding_box()
            y = rect['y'] + rect['height']/2
            if 45 < y < page.viewport_size['height']-30:
                break
            page.mouse.move(page.viewport_size['width']/2, 480)
            page.mouse.wheel(0, 360 if y > 45 else -360)
            page.wait_for_timeout(280)
        b.click()


def capture(page, name):
    if folder := os.environ.get('LISAN_SCREENSHOTS'):
        page.mouse.move(1, 1)
        page.wait_for_timeout(500)
        page.screenshot(path=str(Path(folder) / f'v5-{name}.png'))


def complete(page, day, unknown=False):
    for i, label in enumerate(ANSWERS[day-1]):
        if day > 1 or i > 1:
            visible(page, 'نمونهٔ حل‌شده')
            tap(page, 'آماده‌ام')
        visible(page, f'{DIGITS[i]} از {DIGITS[len(ANSWERS[day-1])]} پاسخ')
        if i == 0 and not unknown and day in (1, 6):
            capture(page, f'day{day}')
        if unknown:
            tap(page, 'نمی‌دانم')
            visible(page, 'این مورد سنجیده نشد')
        elif isinstance(label, tuple):
            for piece in label:
                tap(page, piece)
        else:
            tap(page, label, keyboard=day == 6 and i == 0)
        visible(page, f'{DIGITS[i+1]} از {DIGITS[len(ANSWERS[day-1])]} پاسخ')
        last = i == len(ANSWERS[day-1])-1
        tap(page, 'پایان جلسه' if last else 'بعدی')
    visible(page, f'پایان روز {DIGITS[day]}')
    visible(page, 'نکتهٔ بازآموزی')
    if not unknown:
        visible(page, 'ناموفق  ۰')
        visible(page, 'سنجیده‌نشده  ۰')
        visible(page, 'با کمک درخواستی  ۰')
    print('Day', day, 'completed', len(ANSWERS[day-1]), 'visual activities')


def six_days():
    with offline(360) as page:
        visible(page, 'نمونهٔ حل‌شده')
        tap(page, 'شروع درس')
        for day in range(1, 7):
            if day > 1:
                page.set_viewport_size({'width': 1200, 'height': 1110})
                launch(page, day)
                visible(page, f'پایان روز {DIGITS[day-1]}')
                tap(page, 'ادامهٔ مسیر')
            complete(page, day)
        visible(page, 'مسیر دیداری تمام شد')
        capture(page, 'complete')
        tap(page, 'بازبینی تمرین‌ها')
        visible(page, 'روز ۶')
        visible(page, '۴ از ۴ پاسخ')
        tap(page, 'پایان جلسه')
        visible(page, 'پایان روز ۶')
        print('25 activities, direct file, RTL mobile and desktop, keyboard, resume each day, revisit OK')


if __name__ == '__main__':
    six_days()
