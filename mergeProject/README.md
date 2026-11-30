# Keepy — 통합본

네 사람의 구현을 하나로 합치는 자리. 제출 심사기준이 요구하는 구조(`app/` + `README.md` + `screenshots/`)를
그대로 갖춘다. 선정이 끝나면 이 폴더 내용을 저장소 루트로 올리면 된다.

> **작업 중이다.** 아래 "실행 절차"·"확인 방법"은 심사기준이 요구하는 두 절이고,
> 실기기 검증이 끝나야 측정값과 스크린샷 이름을 채울 수 있다.

## 지금까지 합친 것

| 출처 | 가져온 것 | 상태 |
|---|---|---|
| 희일 | 전체 베이스 — 디자인·테마·제스처·Firebase 동기화·캐릭터 방 | 🟢 |
| 현규 | (앱 소스는 희일 것과 동일) README 형식·MP3 검증 절차 | 🟢 참고 |
| 서윤 | 오늘 요약 카드 | 🟢 희일 쪽에 이미 들어와 있음 |
| 서윤 | 한 달 전체 달력 | 🔴 남음 |
| 서윤 | 편집 모드 순서 바꾸기 | 🔴 남음 |
| 도현 | MP4 OCR (캐시 원본 정리·권한 분기·후보별 기한) | 🔴 남음 |

미니게임(나무 키우기)은 아직 어느 브랜치에도 없어 이번 범위에서 뺐다.

## 실행 절차

| 항목 | 버전·기기 |
|---|---|
| 프레임워크 | Flutter 3.47.5 (stable) |
| SDK | Dart 3.13.4 (Flutter에 포함) |
| 백엔드 | Firebase Authentication + Cloud Firestore (Spark 무료) — `.env` 없이도 로컬 전용으로 실행된다 |
| 실행 기기 | _실기기 모델명·Android 버전 기록 예정_ |

```powershell
cd app
flutter pub get
flutter run --dart-define-from-file=.env
```

`.env` 없이 실행하면 로그인 없는 **로컬 전용(게스트) 모드**로 돈다. 설정 키는
[`app/.env.example`](app/.env.example)에 이름만 있고 값은 비어 있다.

검사·테스트:

```powershell
cd app
flutter analyze
flutter test
```

## 확인 방법

_실기기 검증 후 작성한다. 각 기준을 `### 기준 이름` 소제목으로 두고 그 아래_
_`- 조작:` `- 기대 결과:` `- 스크린샷:` 세 줄을 적는다. 절 끝에 시험 데이터·네트워크 조건._

## 처리 시간

_MP4 인식 실측값 기록 예정 (검토 화면이 `N줄 · 0.00초`로 띄운다)._

## 민감정보

- 실제 Firebase 설정값이 든 `.env`와 `google-services.json`은 저장소에 없다. `.env.example`에는 키 이름만 있다.
- 소스에 API 키·프로젝트 번호가 하드코딩되어 있지 않다 (`app/lib/data/firebase_env.dart`가 `--dart-define-from-file`로 읽는다).
- 빌드 산출물(`build/`, `.dart_tool/`, `.gradle/`)은 커밋하지 않는다.
- 촬영한 사진 원본은 인식이 끝나면 지운다.
