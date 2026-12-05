# 앱스토어 스크린샷

언어 24개(deploy.env 의 LOCALES) 모두 그 언어 화면으로 찍는다. 폴더 이름은 스토어 로케일이다(`en` → `en-US`).

```
raw/<로케일>/0N-*.png        원본 캡처 1320×2868 (iPhone 17 Pro Max 시뮬레이터). 올라가지 않는다
marketing/<로케일>/0N-*.png  제출본 1242×2688. DeployBar 가 이 폴더를 스토어에 올린다
creative/<로케일>/header.png 제품 페이지 헤더 3840×1646
creative/<로케일>/search.png 검색 결과 3840×2560
```

| 장 | 원본 | `-shot` | 화면 |
|---|---|---|---|
| 01 | 01-home | home | 모찌 친구가 먼저 말을 건다 (지난 기록을 기억한다) |
| 02 | 02-conversation | conversation | 해낸 날을 함께 기뻐하는 대화 |
| 03 | 03-path | lookBack | 지나온 길 — 한 주가 모찌모 한 줄로 |
| 04 | 04-records | records | 남긴 것들 — 날짜순 기록과 다음에 해볼 것 |
| 05 | 05-friends | settings | 설정 — 말랑한 친구 아홉 고르기 |

샘플 기록은 그 언어로 심는다(`Mochimo/Services/ScreenshotMode.swift` 의 `samples`).

## 다시 만드는 법

1. DEBUG 로 빌드해 설치한다. 라이트 모드, 상태 막대는 `xcrun simctl status_bar <기기> override --time 9:41 …`
2. 언어마다, 화면마다 실행 인자로 연다 (기기 언어를 바꾸지 않아도 된다):
   `xcrun simctl launch <기기> com.leeo.ReboundJournal -shot home -AppleLanguages "(de)" -AppleLocale de_DE`
   말풍선 타이핑이 끝날 때까지 기다린다(홈 약 14초, 대화 약 25초). 중간에 찍으면 말풍선이 덜 그려진다
3. `xcrun simctl io <기기> screenshot raw/<로케일>/0N-….png`
4. `python3 scripts/make_marketing_screenshots.py [로케일 …]` — 문구는 `scripts/marketing_captions.json`
5. `python3 scripts/make_creative_assets.py [언어 …]` — 헤더 · 검색 결과 (1장 헤드라인과 같은 이야기)
6. `DeployBar --shotplan 모찌모` 로 언어마다 5장 · 헤더 · 검색 결과가 잡히는지 확인한다

## 한국어와 다른 점

말투(존댓말/반말) 설정은 한국어에만 있다. 다른 언어에서는 설정에서 감춰서 05 장의 모습이 조금 다르다.

## 앱 미리보기 영상

손으로 조작하지 않는다. 앱이 `-shot demo` 로 켜지면 그 언어 기록을 심고 스스로 한 바퀴 돈다
(`Mochimo/Services/ScreenshotMode.swift` 의 `MochiDemo`, DEBUG 전용). 그래서 언어마다 같은 동작이 찍힌다.

| 앱 시각 | 장면 | 자막(en-US) |
| --- | --- | --- |
| 0 | 홈: 모찌가 지난 기록을 기억하고 먼저 묻는다 | Your mochi friend speaks first |
| 4.5 | 대화: 모찌가 묻고, 답을 한 글자씩 적어 보내고, 기분 '좋음' 과 낱말을 고르면 모찌가 받아 적고 기뻐한다 | It cheers the days you made it |
| 23.0 | 지나온 길: 한 주가 찹쌀떡 일곱 개로 | Your week as seven little mochi |

```sh
# 1) Debug 빌드를 6.9" 아이폰 시뮬레이터용으로 만들고, 그 시뮬레이터를 켜 둔다
# 2) 녹화 (원본은 docs/screenshots/raw/video/, 커밋하지 않는다)
scripts/take_demo_video.sh <UDID> <Mochimo.app> en-US
# 3) 자막 · 끝 화면 (886x1920 · 무음 AAC · bt709) → docs/screenshots/preview/<로케일>/app-preview.mp4
python3 scripts/make_preview_video.py en-US
```

- 대화 안쪽은 시각이 아니라 모찌가 말을 마칠 때마다 이어진다(`ConversationView` 의 demo 갈래). 30초 안에 들게 시연에서만 말풍선을 두 배쯤 빨리 친다.
- 시연 시각을 바꾸면 `make_preview_video.py` 의 `SCENES` 도 같이 바꾼다. 자막은 예정 시각 뒤 화면이 실제로 바뀐 순간에 맞춘다.
- 기록 날짜는 찍는 날 기준 최근 7일이다(홈 · 지나온 길이 '이번 주' 로 묶는 화면이라 날짜를 박지 않았다).
- 언어를 더하려면 `make_preview_video.py` 의 `COPY` 에 그 로케일 줄(자막 셋 + 끝 화면)을 더한다. 기계번역하지 않는다.
  화면 속 기록은 `ScreenshotMode.samples` 가 그 언어로 심는다. 한국어는 말투(존댓말/반말) 설정을 따른다.
