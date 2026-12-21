"""A separate profile, only unknown responses, then one fresh independent response."""
import json
from pathlib import Path
import tempfile
import zipfile
from test_path_web import offline, launch, visible, tap, capture, complete


def recovery(target):
    with offline() as page:
        tap(page, 'جلسهٔ کوتاه')
        tap(page, 'شروع درس')
        complete(page, 1, unknown=True)
        visible(page, 'سنجیده‌نشده  ۴')
        visible(page, 'درست و مستقل  ۰')
        visible(page, '۰ تمرین جبرانی آماده')
        launch(page, 2)
        visible(page, '۴ تمرین جبرانی آماده')
        visible(page, '۰ مرور سررسیده')
        tap(page, 'تمرین جبرانی')
        visible(page, 'کدام نشانه فتحه است')
        tap(page, 'خط کوتاه بالا')
        visible(page, 'از صف جبرانی خارج شد')
        capture(page, 'recovery')
        tap(page, 'پایان تمرین جبرانی')
        visible(page, '۳ تمرین جبرانی آماده')
        visible(page, 'درست و مستقل  ۰')
        launch(page, 9)
        visible(page, '۳ تمرین جبرانی آماده')
        visible(page, 'بودجهٔ روز ۱۵ دقیقه')
        visible(page, '۰ مرور سررسیده')
        print('Unknown 4/4, after 24h recovered the fatha goal, 3 pending after 7 more days, no independent review')

        tap(page, 'انتقال و بازیابی')
        with page.expect_download() as export:
            tap(page, 'خروجی ZIP')
        export.value.save_as(target)
        with zipfile.ZipFile(target) as backup:
            assert backup.testzip() is None
            events = [json.loads(row) for row in backup.read('events.jsonl').splitlines()]
            remedial = [e for e in events if e.get('practiceOnly')]
            assert len(remedial) == 1 and remedial[0]['result'] == 'pass'
    with offline(day=9) as page:
        tap(page, 'انتقال و بازیابی')
        with page.expect_file_chooser() as picker:
            tap(page, 'بررسی پشتیبان')
        picker.value.set_files(target)
        with page.expect_download() as rollback:
            tap(page, 'ذخیرهٔ پشتیبان')
        with zipfile.ZipFile(rollback.value.path()) as backup:
            assert backup.testzip() is None
            assert not backup.read('events.jsonl').strip()
        tap(page, 'جایگزینی')
        visible(page, 'بازیابی انجام شد')
        visible(page, '۳ تمرین جبرانی آماده')
        visible(page, 'درست و مستقل  ۰')
        visible(page, '۰ مرور سررسیده')
        tap(page, 'تمرین جبرانی')
        visible(page, 'چه چیزی زیر بدنه می‌ماند')
        print('ZIP reimport into fresh profile preserved remediation and next goal')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as tmp:
        recovery(Path(tmp) / 'recovery.zip')
