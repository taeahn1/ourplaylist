# 맥 없이 iOS 앱 만들기: 플레이북

Sharelist를 만들면서 실제로 쓴 방법을 정리했어요. 다음 앱부터는 이 저장소를 **템플릿**으로 복사해서 그대로 따라 하면 돼요.

> 한 줄 요약: **윈도우 PC + GitHub Actions의 클라우드 맥(무료) + App Store Connect API**를 쓰면 맥 없이 개발, 화면 확인, TestFlight 업로드, 스토어 제출까지 거의 전부 자동으로 할 수 있어요.

---

## 0. 전체 구조

```
[윈도우 PC]  코드 작성 · 스크립트 실행 · Claude
    │  ssh (Cloudflare 임시 터널)
    ▼
[GitHub Actions macOS 러너]  최대 약 6시간짜리 클라우드 맥
    · xcodegen → xcodebuild (빌드, 시뮬레이터, UI 테스트 스크린샷)
    · 서명 → IPA → altool로 App Store Connect 업로드
    │
    ▼
[App Store Connect API]  (PC에서 파이썬으로 호출)
    · 인증서, 프로필, 앱 정보, 스크린샷, 빌드 연결, 심사 제출
```

| 구성 요소 | 역할 | 비용 |
|---|---|---|
| GitHub **공개** 저장소 + Actions macOS 러너 | 빌드용 맥 | 무료 |
| Cloudflare quick tunnel (`cloudflared`) | 러너에 SSH로 접속 | 무료 |
| XcodeGen (`project.yml`) | `.xcodeproj`를 텍스트로 관리 (윈도우에서 편집) | 무료 |
| App Store Connect API 키 (`.p8`) | 서명, 업로드, 스토어 자동화 | 개발자 계정(연 $99)에 포함 |
| CloudKit | 서버 없이 데이터 저장, 공유, 푸시 | 무료 |
| GitHub Pages (`docs/`) | 개인정보처리방침, 지원, 초대 페이지 | 무료 |
| Gemini 이미지 API (선택) | 아이콘, 캐릭터, 데모 이미지 생성 | 유료 (소액) |

---

## 1. 처음 한 번만 하는 준비

### 1-1. PC
```powershell
winget install --id GitHub.cli -e
winget install --id Cloudflare.cloudflared -e
pip install pyjwt cryptography requests pillow
```
- `gh auth login --web --git-protocol ssh`를 실행하고, SSH 키(`~/.ssh/id_ed25519.pub`)를 GitHub에 업로드해요.
- `~/.ssh/config`에 아래 블록을 추가해요. HostName은 스크립트가 자동으로 바꿔 줘요.
  ```
  Host mac
    HostName placeholder.trycloudflare.com
    User runner
    ProxyCommand "C:/Program Files (x86)/cloudflared/cloudflared.exe" access ssh --hostname %h
    StrictHostKeyChecking accept-new
    UserKnownHostsFile /dev/null
    ServerAliveInterval 30
  ```

### 1-2. Apple 쪽 (웹에서 직접)
1. **App Store Connect → 사용자 및 액세스 → 통합 → App Store Connect API → 팀 키 "+"**를 눌러요. 권한은 **관리자(Admin)**로 해요.
   - `.p8` 파일은 **한 번만** 다운로드돼요. 받아서 `~/Downloads/AuthKey_<KEYID>.p8`에 두고, 따로 백업도 해 두세요.
   - **Key ID**, **Issuer ID**, **Team ID**(developer.apple.com → 멤버십)를 메모해요.
2. 비밀 정보는 전부 **`~/.sharelist-ci`** 폴더에 모아 둬요. 앱마다 `~/.<앱이름>-ci`로 따로 만들어도 돼요. **저장소에는 절대 넣지 마세요.**
   - `asc.py`: App Store Connect API 클라이언트. KEY_ID, ISSUER, 키 경로만 바꾸면 돼요.
   - `dist2.key`, `dist2.p12`: 배포 인증서 개인키 (아래 3-1 참고)
   - `profiles.txt`, `*.mobileprovision`: 프로비저닝 프로필
   - `ck_token`: CloudKit 관리 토큰
   - `upload_shots.py`, `store_setup.py`, `submit.py`, `gen.py`: 스토어 자동화와 이미지 생성 스크립트

---

## 2. 새 앱 시작하기

1. 이 저장소를 복사해요. `OurSongs/`의 Swift 코드는 지우고 새로 짜요.
2. `project.yml`에서 바꿀 것:
   - `name`, 번들 ID(`io.github.<깃허브아이디>.<앱>`): 겹칠 일이 없어서 추천해요.
   - `CFBundleDisplayName`, 권한 문구(`NS…UsageDescription`)
   - iPad를 지원한다면 `UISupportedInterfaceOrientations~ipad`에 **4방향 모두** 넣어야 해요. 안 넣으면 업로드가 거부돼요.
   - 쓰는 기능만 entitlements에 넣어요 (iCloud, 푸시, App Groups 등).
3. `.gitattributes`에 `* text=auto eol=lf`를 넣어요. 셸 스크립트가 CRLF면 맥에서 `pipefail` 오류가 나요.
4. `docs/index.html`(개인정보처리방침, 지원)을 고친 뒤 GitHub Pages를 켜요.
   ```bash
   gh api -X POST repos/<owner>/<repo>/pages -f "source[branch]=main" -f "source[path]=/docs"
   ```
5. **App Store Connect에 앱 등록**(웹): 앱 → "+" → 이름, 번들 ID, SKU를 입력해요. 이름은 전 세계에서 겹치면 안 돼요.

---

## 3. 서명 (한 번 세팅하면 계속 재사용)

### 3-1. 배포 인증서는 **PC에서 키를 만들어** 보관하기
클라우드 맥의 키체인에서는 개인키를 꺼낼 수 없어요("User interaction is not allowed"). 그래서 키는 반드시 PC에서 만들어요.
```bash
openssl req -new -newkey rsa:2048 -nodes -keyout dist.key -subj "/CN=App Dist/O=<TEAMID>" -out dist.csr
# asc.py로 POST /v1/certificates  {certificateType: DISTRIBUTION, csrContent}
openssl x509 -inform der -in dist.cer -out dist.pem
openssl pkcs12 -export -legacy -inkey dist.key -in dist.pem -out dist.p12 -passout pass:<비번>
```

### 3-2. App ID 기능과 프로필 (API)
- 번들 ID 등록: `POST /v1/bundleIds`
- 기능 켜기: `POST /v1/bundleIdCapabilities`
  - 예: `PUSH_NOTIFICATIONS`, `APP_GROUPS`, `ICLOUD`
  - iCloud는 `settings: ICLOUD_VERSION=XCODE_6`가 필요해요.
- 프로필 만들기: `POST /v1/profiles` (`IOS_APP_STORE`, 번들 ID와 인증서 연결)
  - **기능이나 컨테이너를 바꾸면 프로필을 지우고 다시 만들어야 반영돼요.**

### 3-3. ⚠️ API로 안 돼서 웹에서 직접 해야 하는 것
| 작업 | 위치 |
|---|---|
| **iCloud 컨테이너 만들기** | developer.apple.com → Identifiers → "+" → **iCloud Containers** (App IDs가 아니에요!) |
| 컨테이너, App Group을 App ID에 **연결** | App ID → iCloud / App Groups 옆 **Edit** → 체크 → **Save** (오른쪽 위 Save를 꼭 눌러야 해요) |
| **App Group 만들기** | Identifiers → "+" → App Groups |
| MusicKit 같은 **App Services** | App ID → "App Services" 탭 |
| CloudKit 스키마를 **프로덕션에 배포** | CloudKit Console → Deploy Schema Changes |
| 앱 개인정보 응답 **게시** | App Store Connect → 앱이 수집하는 개인정보 → **게시(Publish)** |
| **앱 규정 준수** 설문 (보안, AI) | App Store Connect → 일반 정보 → 앱 규정 준수 |

> 컨테이너 ID가 "not available"이라고 나오면 같은 문자열로 **App ID를 실수로 만든 경우**예요. 다른 이름(예: `…​.data`)으로 만들면 돼요.

---

## 4. 매일 하는 개발 루프

```bash
gh workflow run dev-mac.yml -f minutes=330   # 클라우드 맥 켜기 (최대 약 6시간)
bash scripts/connect.sh                      # 접속 + 서명 키/프로필/API 키 설치
bash scripts/loop.sh                         # 코드 전송 → 빌드 → UI 테스트 → shots/에 스크린샷
```
- 스크린샷은 `OurSongsUITests/ScreenshotTests.swift`가 찍어요. 화면을 하나 추가하면 테스트에 `shot(app, "이름")`도 한 줄 추가해요.
- **데모 모드**: `-demo` 실행 인자를 주면 iCloud 없이 샘플 데이터로 실행돼요. 시뮬레이터, 테스트, 스토어 스크린샷이 전부 이 모드를 써요.
- 시뮬레이터는 서명이 없어서 iCloud, MusicKit 같은 **실제 연동은 확인이 안 돼요**. 그건 TestFlight로 실기기에서 확인해요.

### 클라우드 맥 사용 팁
- 오래 걸리는 작업은 `nohup … &`으로 **맥 안에서 백그라운드로** 돌리고, 결과 파일만 가져와요. 터널이 자주 끊겨요.
- 코드를 tar로 보내다 끊기면 파일이 지워진 채로 남아요. **GitHub에 push한 뒤 맥에서 `git reset --hard origin/main`으로 받는 게 가장 안정적**이에요.
- 시뮬레이터 두 대 + 빌드를 동시에 돌리면 맥이 과부하로 멈춰요. **순서대로** 돌리세요.
- UI 테스트에 환경 변수를 넘길 때는 **`TEST_RUNNER_` 접두어**를 붙여야 테스트 프로세스까지 전달돼요.

---

## 5. TestFlight에 올리기

```bash
# 맥에서 실행
PROFILE_UUID=<앱 프로필> EXT_PROFILE_UUID=<확장 프로필> ASC_KEY_ID=… ASC_ISSUER_ID=… TEAM_ID=… \
  bash scripts/release.sh
```
`release.sh`가 하는 일:
1. 빌드 번호를 `날짜시각`으로 자동 지정해요 (`CURRENT_PROJECT_VERSION`).
2. **수동 서명 + Apple Distribution**으로 archive를 만들어요.
3. `exportArchive`로 IPA를 만들어요.
4. **`xcrun altool --upload-app --apiKey`**로 업로드해요. Xcode 계정 세션은 금방 만료되니 쓰지 마세요.

업로드하고 10~15분 뒤 처리가 끝나면 TestFlight에 떠요. 내부 테스터 그룹을 한 번 만들고 "모든 빌드에 접근"을 켜 두면 새 빌드가 자동으로 배포돼요.

---

## 6. App Store 제출

1. `store/metadata.json`: 이름, 부제, 설명, 키워드, URL을 언어별로 적어요.
   - 이름과 부제는 각각 30자, 키워드는 100자 이하예요. **키워드에 다른 회사 상표는 넣지 마세요.**
2. `store_setup.py`: 카테고리, 연령 등급, 가격(무료), 판매 국가, 설명, 심사 연락처를 API로 입력해요.
3. 스토어 스크린샷:
   - `bash scripts/storeshots.sh`: 6.9″ iPhone과 13″ iPad, 언어별로 찍어요.
   - `python store/compose.py store/raw store/out`: 캡션과 배경을 합성해요.
   - `upload_shots.py`로 업로드해요.
4. **웹에서 직접**: 앱 개인정보 **게시**, 앱 규정 준수 설문 (3-3 표 참고)
5. `python submit.py <빌드번호>`: 처리가 끝나길 기다렸다가 빌드를 연결하고 **심사 제출**까지 해요.
   - 제출이 막히면 응답의 `associatedErrors`에 웹에서 해야 할 일이 정확히 나와요.

### 거절 예방 체크리스트
- [ ] 심사관 기기에 iCloud가 꺼져 있어도 앱이 안내 화면을 보여 주는지
- [ ] 구독이 필요한 기능(Apple Music 등)이 구독 없이도 친절한 메시지를 보여 주는지
- [ ] 심사 메모에 **테스트 순서**, 필요한 조건(iCloud), **백그라운드 모드를 쓰는 이유**를 적었는지
- [ ] 스크린샷이 **현재 UI**와 같은지
- [ ] 데모, 스크린샷 콘텐츠에 **실제 가수 이름이나 앨범 아트**가 없는지 (가상 곡과 AI 이미지 사용)
- [ ] 사용자 콘텐츠(메모 등)가 있으면 신고, 나가기, 삭제 기능이 있는지
- [ ] 개인정보처리방침과 지원 URL이 실제로 열리는지 (영어 우선)

---

## 7. 실제로 겪은 함정 모음

| 증상 | 원인 | 해결 |
|---|---|---|
| 앱이 켜지자마자 꺼짐 | 서명 없이 archive해서 **iCloud entitlements가 빠짐** | 수동 서명으로 archive, `codesign -d --entitlements`로 확인 |
| `Ad Hoc code signing is not allowed with SDK iOS 26` | 최신 SDK는 ad-hoc 서명 금지 | 배포 인증서로 바로 서명 |
| `Your team has no devices` | 개발 프로필은 기기 등록이 필요 | App Store 프로필로 수동 서명 |
| 업로드 거부: iPad 방향 | iPad 멀티태스킹 규칙 | `~ipad` 방향 4개 모두 넣기 |
| 업로드 거부: SDK 버전 | 최신 Xcode 필수 | `DEVELOPER_DIR=/Applications/Xcode_26.x.app/...` |
| 홈 화면 이름이 `CFBundleDisplayName` | InfoPlist.xcstrings에 **영어 값이 없음** | en과 ko 값 모두 채우기 |
| 초대 링크: "링크를 만들 수 없어요" | 프로덕션 스키마에 **`cloudkit.share` 타입 없음** | 스키마에 추가하고 Deploy |
| 카톡에서 초대 링크를 누르면 iCloud 로그인 화면 | 카톡 인앱 브라우저는 앱으로 넘겨주지 않음 | 자체 페이지(`join.html`) → `sharelist://` 커스텀 스킴 |
| Apple Music 곡을 못 찾음 (`MusicDataRequest.Error 1`) | 미국 스토어 ID가 한국 스토어에 없음 | 곡별로 조회하고, 실패하면 제목·가수로 다시 검색. 하나 실패해도 계속 진행 |
| 아무 오류 없이 빈 플레이리스트 | 한 곡 실패로 전체가 중단됨 | 곡마다 따로 처리, `edit(playlist, items:)` 사용 |
| YouTube 재생목록이 YouTube 앱에서 열림 | `watch_videos` 주소는 youtube.com | 임시 목록 ID(`TLGG…`)를 받아서 `music.youtube.com`으로 열기 |
| `Account credentials have expired` | Xcode 계정 세션 만료 | altool + API 키로 업로드 |
| 스키마 필드를 지우고 싶음 | CloudKit 프로덕션은 **추가만 가능** | 처음부터 신중하게, 안 쓰는 필드는 그냥 둠 |
| 키보드가 "다음" 버튼을 가림 | 고정 레이아웃 | ScrollView + `scrollDismissesKeyboard` |

---

## 8. Claude에게 새 앱 시작을 맡길 때 프롬프트 예시

```
새 iOS 앱을 만들자. 이 저장소(ourplaylist)를 템플릿으로 써.
- 앱 아이디어: …
- 타깃: iPhone(+iPad), 한국어/영어
- 서버: CloudKit (계정 없음)
- 디자인: 따뜻하고 미니멀, 토스 스타일
PLAYBOOK.md 순서대로 진행하고, 웹에서 내가 해야 하는 일은 그때그때 한국어로 단계별로 알려줘.
비밀 정보는 ~/.<앱이름>-ci에 저장해.
```

---

## 9. 다음 앱 시작 순서 (요약)
1. 템플릿 복사 → `project.yml`, 번들 ID, 이름 바꾸기
2. App Store Connect에 앱 등록 (웹)
3. `asc.py`로 번들 ID, 기능, 프로필 만들기 (필요하면 iCloud 컨테이너와 App Group은 웹에서)
4. `gh workflow run dev-mac.yml` → `connect.sh` → `loop.sh`로 개발
5. `release.sh` → TestFlight에서 실기기 확인
6. 스토어 메타데이터, 스크린샷 → 웹 설문 → `submit.py`
