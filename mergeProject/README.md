# Keepy — 종이 메모 가져오기 (MP4)

한성대학교 고급모바일프로그래밍 미니프로젝트 #2109 할 일 앱의 통합본입니다. Android에서 종이 메모를 촬영하거나 앨범에서 선택하면 Google ML Kit이 기기에서 한국어 텍스트를 인식합니다. 후보 제목과 기한을 수정하고 선택한 항목을 할 일로 저장할 수 있습니다.

## 실행 절차

- Flutter 3.47.5 (stable)와 Dart 3.13.4
- Android 확인 대상은 Android Studio의 Medium Phone API 36.1 에뮬레이터 또는 Android 실기기입니다. 실기기 모델 및 OCR 실측은 아래 검증 상태를 참고하세요.

저장소 루트에서 실행합니다.

```powershell
cd mergeProject/app
flutter pub get
flutter devices
flutter run
```

위 명령은 로컬 게스트 모드로 실행합니다. Firebase 로그인과 동기화까지 확인하려면 [Firebase 설정 절차](../heeil/docs/MP3_따라하기.md)를 따라 통합 앱의 `.env.example`을 `.env`로 복사해 값을 채운 뒤, 같은 폴더에서 다음 명령을 사용합니다.

```powershell
flutter run --dart-define-from-file=.env
```

## 확인 방법

### 사진→후보→저장

- 조작: 목록 입력 바의 카메라 버튼을 누르고 **촬영** 또는 **사진 선택**으로 시험용 메모를 가져옵니다. 후보 제목과 기한을 수정하고 일부 후보의 체크를 해제한 뒤 **N개 추가**를 누릅니다.
- 기대 결과: 사진의 줄이 후보로 표시되고 선택한 후보만 수정한 제목과 기한으로 할 일 목록에 추가됩니다.
- 스크린샷: `screenshots/01_import_entry.png` (가져오기 입구 — 촬영·사진 선택). 후보 검토(`03_review`)·후보별 기한(`04_review_due`)·저장 후 목록(`05_saved_main`)은 **Android 실기기 캡처가 필요합니다** — 데스크톱·웹에는 ML Kit 플러그인이 없어 앱이 샘플 폴백으로 빠지고 검토 화면에 '샘플' 배지가 붙습니다.

### 비행기 모드 인식

- 조작: Android 기기에서 비행기 모드를 켜고 Wi-Fi를 끈 뒤 같은 메모를 가져옵니다.
- 기대 결과: 후보 목록이 열리고 처리 시간이 표시됩니다.
- 스크린샷: `screenshots/06_airplane_review.png` — **Android 실기기 캡처가 필요합니다.**

### 원본 미저장·권한 거부 안내

- 조작: 디버그 앱에서 가져오기 전후에 `adb shell run-as kr.ac.hansung.keepy ls -R cache`를 실행해 캐시를 비교합니다. Android 설정에서 Keepy의 카메라 권한을 끄고 **촬영**을 누른 다음 권한 요청을 거부합니다.
- 기대 결과: 이번 가져오기로 생성된 사진 복사본이 앱 캐시에 남지 않고, 카메라 권한을 거부하면 앱이 안내를 표시합니다.
- 스크린샷: `screenshots/07_permission_camera.png` · `08_permission_photo.png` · `09_cache_empty.png` — **Android 실기기 캡처가 필요합니다.**

### 처리 시간 측정값·민감정보 없음

- 조작: 시험용 인쇄물과 손글씨를 각각 가져와 후보 화면에 표시되는 시간을 기록합니다. 입력 데이터와 캡처에 실제 개인정보가 포함됐는지 확인합니다.
- 기대 결과: 사진에서 텍스트를 인식한 시간이 초 단위로 표시됩니다. 인식 목표는 3초 이내이며, 시간을 초과하면 다시 시도하라는 안내가 표시됩니다.
- 스크린샷: `screenshots/03_review.png` (검토 화면의 `N줄 · 0.00초`) — **Android 실기기 캡처가 필요합니다.** 측정값은 기기에서 띄운 값을 그대로 적습니다.

### 부가 화면 (기기 없이 캡처함)

위젯 테스트로 실제 화면을 그대로 그려서 받은 캡처입니다 (`flutter test test/mp4_screenshots_test.dart --dart-define=KEEPY_PREVIEWS=<폴더>`).

- `screenshots/10_month_calendar.png` — 한 달 달력
- `screenshots/11_reorder_editing.png` — 순서 편집(손잡이로 끌어 옮기기)
- `screenshots/12_main_list.png` — 메인 목록·태그·오늘 요약

**시험 데이터**는 실제 개인정보가 없는 세 줄짜리 메모를 사용합니다. 예시 문구는 ‘자료 읽기’, ‘발표 연습’, ‘과제 제출’입니다.

**네트워크 조건**은 일반 실행과 비행기 모드(Wi-Fi 끔)입니다. Firebase 동기화를 확인할 때는 온라인으로 실행합니다.

## 검증 상태

정적 분석, 자동 테스트, Android 디버그 APK 빌드는 아래 명령으로 재현할 수 있습니다.

```powershell
cd mergeProject/app
flutter analyze
flutter test
flutter build apk --debug
```

Android 기기에서의 OCR 처리 시간과 제출용 캡처는 기기 검증 후 기록합니다. 캡처 순서와 파일명은 [스크린샷 체크리스트](screenshots/README.md)에 있습니다.

## 스와이프 디자인 지침

설정·메인·날짜 탭과 주간 달력은 손을 놓은 위치에 속도로 예상한 이동 거리를 더해 스냅할 페이지를 정합니다. 짧게 튕겨도 다음 페이지로 넘어가고, 천천히 조금만 끌었다 놓으면 원래 페이지로 돌아옵니다.

| 원본 템플릿의 확정값 | 설정 |
|---|---|
| 감속률 | 0.999 |
| 스프링 주기 / 감쇠비 | 210ms / 0.65 |
| 플릭 기준 속도 | 0.13px/ms (Flutter에서 130px/s) |
| 가장자리 저항 계수 / 최대 이동 설정 | 0.2 / 1칸 |

값은 [SwipeFeel.mine](app/lib/util/swipe_feel.dart)에서 관리합니다. [전체 탭](app/lib/pages/home_shell.dart)과 [주간 달력](app/lib/widgets/week_calendar.dart)의 PageView는 pageSnapping을 false로 두어 SwipeFeelPageScrollPhysics가 페이지 전환을 처리하도록 합니다.

[할 일 카드](app/lib/widgets/task_tile.dart)는 드래그 중 손의 이동을 즉시 반영합니다. 오른쪽으로 밀면 삭제 버튼이 열리거나 닫히는 위치로 스냅합니다. 왼쪽으로 밀면 날짜 다이얼에 표시된 기한을 선택하고 카드가 돌아옵니다.

웹에서 전체 탭을 확인할 때는 메인 화면의 빈 영역에서 좌우로 튕겨 봅니다. 카드 위에서는 해당 카드의 날짜·삭제 제스처가 동작합니다.

## 통합 기능

| 출처 | 반영 내용 |
|---|---|
| 희일 | 색·글꼴·모션 토큰, 제스처 전부(스와이프 느낌 템플릿·스냅 다이얼·삭제·날짜 세로 전환), 유리 탭 바, 로컬 저장, Firebase 동기화 코드, 다크·화이트 테마 |
| 현규 | MP3 Firebase 연동 검증(에뮬레이터 2대)과 확인 절차, README 형식 |
| 도현 | MP4 OCR — 가져오기 캐시 정리, 권한 안내, 후보별 기한, 결과 복구 |
| 서윤 | **화면 골격과 그림** — 오리 캐릭터, 방 장면, 오늘 통계 헤더, 할 일 타일 모양, 섹션 머리, 밑줄 필터 탭, 오늘 요약 카드, 완료 접기·비우기, 빈 상태, 알약. 그리고 월간 달력과 드래그 순서 편집 |

화면의 **짜임새와 그림은 서윤의 v0.7.0**에서, **색·글꼴·움직임은 희일**에서 왔습니다.
오리 그림은 서윤의 `game/duck_painter.dart`, 방 장면은 `ui/game/pool_page.dart`를 옮긴 것입니다
([duck_art.dart](app/lib/widgets/duck_art.dart) · [room_scene.dart](app/lib/widgets/room_scene.dart)).

도현의 MP5 나무 키우기 구현은 `dev` 브랜치의 `dohyeon/app`에 있습니다. 이 통합본에는 아직 넣지 않았습니다.
