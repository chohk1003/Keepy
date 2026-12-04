# screenshots

제출용 화면 캡처. **MP4(종이 메모 가져오기) 재제출 기준.**

## 규칙 (2026-11-30 개정 심사기준)

- 파일 이름은 화면 순서대로 `01_`, `02_` … 번호 접두
- **최대 12장**, 한 장 **2MB 이하** (넘으면 자동 평가에서 빠지고 강사가 따로 확인)
- `README.md`의 `- 스크린샷:` 줄에 적은 파일 이름과 **철자까지 같아야** 한다
- 실명·연락처·실제 인물 사진이 화면에 없어야 한다

```powershell
# 2MB 넘는 파일 찾기 — 결과가 비어 있어야 한다
Get-ChildItem mergeProject\screenshots -Filter *.png | Where-Object Length -gt 2MB
```

## 찍을 목록

| 파일 | 내용 | 기준 | 상태 |
|---|---|---|---|
| `01_import_entry.png` | 가져오기 화면 — [촬영] [사진 선택] | ① 사진→후보→저장 | 🟢 있음 (위젯 캡처) |
| `02_source_photo.png` | 시험용 종이 메모 원본 (개인정보 없는 것) | ① | 🔴 실기기 |
| `03_review.png` | 후보 검토 — 체크·제목 수정·`N줄 · 0.00초` | ① ④ | 🔴 실기기 |
| `04_review_due.png` | 후보별 마감일 지정 | ① | 🔴 실기기 |
| `05_saved_main.png` | 저장 후 메인 목록 (검토 화면에서 이어진 것) | ① | 🔴 실기기 |
| `06_airplane_review.png` | 비행기 모드(상태바 ✈)에서 인식 성공 | ② 비행기 모드 | 🔴 실기기 |
| `07_permission_camera.png` | 카메라 권한 거부 안내 | ③ 권한 거부 안내 | 🔴 실기기 |
| `08_permission_photo.png` | 사진 접근 거부 안내 | ③ | 🔴 실기기 |
| `09_cache_empty.png` | `adb shell run-as kr.ac.hansung.keepy ls -R cache` — 원본 없음 | ③ 원본 미저장 | 🔴 실기기 |
| `10_month_calendar.png` | 한 달 달력 (오늘 요약 카드가 같이 보이게) | 부가 | 🟢 있음 (위젯 캡처) |
| `11_reorder_editing.png` | 편집 모드 손잡이로 순서 바꾸는 중 | 부가 | 🟢 있음 (위젯 캡처) |
| `12_main_list.png` | 메인 목록·태그·오늘 요약 | 부가 | 🟢 있음 (위젯 캡처) |

## 기기 없이 찍는 법 (부가 화면)

위젯 테스트가 실제 화면을 그대로 그려서 PNG 로 떨군다. 390×844 · 픽셀비 2 로 통일된다.

```powershell
cd app
flutter test test/mp4_screenshots_test.dart --dart-define=KEEPY_PREVIEWS=..\screenshots
```

🔴 표시는 **이 방법으로 대신할 수 없다.** 데스크톱·웹에는 ML Kit 플러그인이 없어
인식이 샘플 폴백으로 빠지고 앱이 검토 화면에 '샘플' 배지를 붙인다 — 인식 증거가 되지 않는다.
카메라·권한 거부·비행기 모드·앱 캐시 확인도 마찬가지로 실기기에서만 나온다.

## 찍기 전에

- 첫 실행 샘플 7개(`app/lib/state/app_state.dart`의 `_seed()`)를 그대로 쓸지 지울지 정한다
- 같은 기기·같은 해상도로 통일한다
- 처리 시간은 검토 화면이 띄우는 값을 그대로 README 표에 적는다
