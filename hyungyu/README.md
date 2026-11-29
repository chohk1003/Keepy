# Keepy — MP3 백엔드 동기화 할 일 앱

한성대학교 고급모바일프로그래밍 미니프로젝트 #2109 할 일 앱

MP2에서 완성한 로컬 할 일 앱을 **Firebase**에 연결해, 할 일이 서버에 저장되고
**두 기기에서 같은 목록**이 보이도록 했습니다. 오프라인에서 작성한 항목은 온라인으로 돌아오면 서버에 반영됩니다.

## BaaS 선택

**Firebase (Authentication + Cloud Firestore)**

| 비교 | Firebase | Supabase |
|---|---|---|
| Flutter 지원 | 공식 FlutterFire 패키지 | 공식 패키지 |
| 오프라인 | SDK가 쓰기를 기기에 쌓아 두었다가 온라인이 되면 자동 전송 (앱을 껐다 켜도 유지) | 오프라인 큐를 직접 구현해야 함 |
| 실시간 반영 | `snapshots()`로 바로 수신 | Realtime 채널 설정 필요 |
| 데이터 모델 | 문서형 — 앱의 JSON(`Task.toJson`)을 그대로 저장 | 관계형 — 테이블 설계와 변환 코드 필요 |
| 무료 요금제 | Spark (카드 등록 없음) | Free |

선택 이유

1. MP3의 핵심인 **오프라인 작성 → 온라인 복귀 반영**을 SDK가 기본으로 처리합니다.
2. MP2에서 로컬 저장에 쓰던 JSON 구조를 **변환 없이** 서버 문서로 올릴 수 있습니다.
3. 다른 기기의 변경을 실시간으로 받는 기능이 내장되어 있어 "기기 B 새로고침"이 사실상 필요 없습니다.

## 구조

```
AppState ──► SyncStore ──┬─► LocalStore (shared_preferences)   항상 먼저 저장, 화면은 여기서 읽음
   ▲                     └─► FirestoreBackend ──► users/{uid}/tasks/{taskId}
   └── applyRemote ◄──────── 실시간 수신 (snapshots)
```

- **로컬 우선(local-first)**: 화면은 항상 로컬 데이터로 그립니다. 서버가 느리거나 끊겨도 앱이 멈추지 않습니다.
- **로그인**: 이메일/비밀번호. 익명 로그인은 기기마다 다른 사용자가 되어 두 기기가 같은 목록을 볼 수 없어 쓰지 않았습니다.
- **로그인 전(게스트)**: 이 기기에만 저장합니다. 로그인하면 그동안 쓴 할 일이 계정으로 올라가 합쳐집니다.
- **로그아웃**: 이 기기의 목록은 남고 동기화만 멈춥니다.
- **데이터 위치**: 사용자별로 `users/{로그인 사용자 id}/tasks/{할 일 id}` 문서 하나에 할 일 하나.

| 파일 (`app/lib/`) | 역할 |
|---|---|
| `data/sync_store.dart` | 로컬 우선 동기화 계층, LWW 병합 |
| `data/firestore_backend.dart` | Firestore 읽기·쓰기·실시간 수신 |
| `data/auth_service.dart` | 이메일/비밀번호 로그인 |
| `data/firebase_env.dart` | `.env`에서 Firebase 설정값 읽기 |
| `pages/account_page.dart` | 로그인·회원가입·로그아웃 화면 |
| `state/app_state.dart` | `applyRemote`(서버 변경 반영), 삭제 tombstone |
| `firestore.rules` (app/) | Firestore 보안 규칙 |

## 동기화 충돌 처리 방침

1. **항목 단위 Last-Write-Wins(LWW)** — 같은 할 일을 두 기기에서 고치면 `updatedAt`(마지막 수정 시각)이 더 늦은 쪽이 이깁니다.
   서로 다른 할 일끼리는 영향을 주지 않습니다.
2. **서버에서도 강제** — Firestore 보안 규칙이 서버에 있는 것보다 **오래된 버전으로 덮어쓰기를 거절**합니다
   (`updatedAtMs` 비교). 오프라인이던 기기가 나중에 옛날 값을 올려도 다른 기기의 최신 수정이 지워지지 않습니다.
3. **로그인 직후에는 받고 나서 올림** — 서버를 먼저 읽어 병합한 뒤, 이 기기 쪽이 더 최신인 항목만 올립니다.
4. **삭제는 tombstone** — 문서를 지우지 않고 `deleted: true`로 표시합니다. 오프라인 기기에도 삭제가 전달되고,
   지운 항목이 옛 데이터 때문에 되살아나지 않습니다. 화면에서는 보이지 않습니다.
5. **샘플 데이터** — 첫 실행 샘플 7개는 기기마다 같은 id와 아주 오래된 수정 시각으로 만듭니다.
   두 기기에서 로그인해도 두 벌로 늘지 않고(`sample-1`~`sample-7` 한 벌), 다른 기기에서 고치거나 지운 샘플이 되살아나지 않습니다.
6. **한계** — 수정 시각은 각 기기의 시계를 쓰므로 기기 시계가 크게 틀리면 판정이 어긋날 수 있습니다.
   완료 기록과 설정은 기기별로 저장하고 동기화하지 않습니다.

## 백엔드 설정 절차

Firebase 콘솔에서 처음 한 번만 설정합니다.

1. https://console.firebase.google.com → **프로젝트 만들기** (Google 애널리틱스 끔, Spark 무료 요금제)
2. **Android 앱 등록** — 패키지 이름 `kr.ac.hansung.keepy` → `google-services.json` 다운로드
   (이 파일은 프로젝트에 넣지 않고, 안의 값 4개만 `.env`에 옮겨 적음)
3. **보안 → Authentication** → 시작하기 → 로그인 방법 → **이메일/비밀번호** 사용 설정
4. **데이터베이스 및 스토리지 → Firestore** → 데이터베이스 만들기 → Standard, 위치 `asia-northeast3 (Seoul)`, 프로덕션 모드
5. Firestore **규칙** 탭에 `app/firestore.rules` 내용을 붙여넣고 **게시**

화면별 버튼 위치와 문제 해결까지 담은 자세한 절차: [`app/docs/MP3_setup.md`](app/docs/MP3_setup.md)

## 실행 절차

| 항목 | 버전·기기 |
|---|---|
| 프레임워크 | Flutter 3.47.5 (stable) |
| SDK | Dart 3.13.4 (Flutter에 포함) |
| 백엔드 | Firebase Authentication + Cloud Firestore (Spark 무료 요금제) |
| 실행 기기 | Android 에뮬레이터 2대 — 기기 A: Pixel 6a (API 35), 기기 B: Medium Phone (API 36.1) |

### 1. 설정 키 파일 만들기

최상위의 **`.env.example`을 `app/.env`로 복사**하고, `google-services.json`에서 값을 찾아 채웁니다.

| `.env` 항목 | `google-services.json`에서 찾을 것 |
|---|---|
| `FIREBASE_API_KEY` | `current_key` |
| `FIREBASE_APP_ID` | `mobilesdk_app_id` |
| `FIREBASE_MESSAGING_SENDER_ID` | `project_number` |
| `FIREBASE_PROJECT_ID` | `project_id` |

> 실제 키는 코드에 넣지 않고 `.env`로만 전달합니다. `.env`는 `.gitignore`에 등록되어 있고 제출물에 포함하지 않았습니다.
> `.env` 없이 실행하면 로그인 없이 이 기기에만 저장하는 게스트 모드로 실행됩니다.

### 2. 실행

```bash
cd app
flutter pub get
flutter run --dart-define-from-file=.env
```

검사·테스트:

```bash
cd app
flutter analyze
flutter test
```

Android Studio에서는 **Run → Edit Configurations → Additional run args**에 `--dart-define-from-file=.env`를 넣고 ▶ 실행합니다.
(경로에 한글·공백이 없어야 Android 빌드가 안정적입니다.)

## 확인 방법

### 두 기기 동기화

- 조작: 에뮬레이터 2대에서 **설정 탭 → 계정**으로 같은 테스트 계정에 로그인하고, 기기 A에서 `미니프로젝트3제출`을 추가한다. 이어서 기기 B에서 할 일을 수정·삭제해 본다
- 기대 결과: 기기 A에서 추가한 항목이 기기 B 목록에 표시되고, 기기 B의 수정·삭제도 기기 A에 반영된다 (실시간 수신, 늦으면 앱을 다시 열어 새로고침)
- 스크린샷: 01_deviceA_add.png, 02_deviceB_synced.png

### 오프라인 작성 후 반영

- 조작: 기기 B를 비행기 모드로 바꾸고 `심부름`을 추가한 뒤, 비행기 모드를 해제한다
- 기대 결과: 오프라인에서도 기기 B 목록에 바로 추가되고, 온라인으로 돌아오면 기기 A 목록(할 일 6 → 7)과 Firebase 콘솔 `users/{uid}/tasks`에 `심부름` 문서가 한 번만 생긴다
- 스크린샷: 03_offline_add.png, 04_online_synced.png, 05_console.png

### 충돌 처리 방침

- 조작: 이 README의 '동기화 충돌 처리 방침' 절을 연다
- 기대 결과: 같은 할 일을 두 기기에서 고치면 `updatedAt`이 더 늦은 쪽 값이 남는다(항목 단위 Last-Write-Wins). 서버 규칙이 오래된 쓰기를 거절하고, 삭제는 tombstone으로 전달된다
- 스크린샷: 05_console.png

### 키 분리

- 조작: 제출 ZIP 최상위와 `app/` 폴더를 확인하고 소스에서 키 값을 검색한다
- 기대 결과: 설정 키는 `.env.example`(키 이름만, 값은 빈칸)로 분리되어 있고, `.env`·`google-services.json`은 없으며, 코드에 API 키가 하드코딩되어 있지 않다 (`lib/data/firebase_env.dart`가 `--dart-define-from-file=.env`로 읽음)

시험 데이터: lib/state/app_state.dart (첫 실행 샘플 할 일 7개), 동기화 확인 입력 `미니프로젝트3제출`·`심부름`, 가짜 이메일 테스트 계정

네트워크: 온라인 (오프라인 반영은 기기 B만 비행기 모드 전환 후 해제)

## 스크린샷

| 파일 | 내용 |
|---|---|
| `01_deviceA_add.png` | 기기 A(Pixel 6a)에서 `미니프로젝트3제출`을 추가한 화면 |
| `02_deviceB_synced.png` | 기기 B(Medium Phone)에 같은 항목이 동기화된 화면 |
| `03_offline_add.png` | 기기 B 비행기 모드(상태바 ✈)에서 `심부름` 추가 |
| `04_online_synced.png` | 비행기 모드 해제 후 기기 A에 `심부름`이 반영된 화면 (할 일 6 → 7) |
| `05_console.png` | Firebase 콘솔 Firestore — `users/{uid}/tasks`의 `심부름` 문서 (`deleted`·`updatedAt`·`updatedAtMs` 필드) |

## 민감정보

- 실제 Firebase 설정값이 든 `.env`와 `google-services.json`은 제출물에 없습니다. `.env.example`에는 키 이름만 있습니다.
- 코드에 API 키·프로젝트 번호가 하드코딩되어 있지 않습니다.
- 빌드 폴더(`build`, `.dart_tool`)는 제외했습니다.
