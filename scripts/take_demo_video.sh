#!/bin/bash
# 앱 미리보기 영상의 원본을 녹화한다. 손으로 몰지 않는다.
#
#   scripts/take_demo_video.sh <아이폰 6.9" 시뮬레이터 UDID> <Mochimo.app(Debug, iphonesimulator)> <스토어 로케일...>
#
# 앱은 `-shot demo` 로 켜지면 그 언어 기록을 심고 스스로 한 바퀴 돈다(Mochimo/Services/ScreenshotMode.swift 의 MochiDemo):
# 홈에서 모찌가 먼저 말을 건다 → 대화에서 답을 적어 보내고 기분을 고르면 모찌가 함께 기뻐한다 → 지나온 길.
# 원본은 docs/screenshots/raw/video/<로케일>.mov(VIDEO_DIR 로 바꿀 수 있다, 커밋하지 않는다),
# 홈이 뜬 시각(녹화 시작부터 초)은 <로케일>.t0. 이어서 scripts/make_preview_video.py 가 자막을 입힌다.
set -euo pipefail
cd "$(dirname "$0")/.."
D="$1"; APP="$2"; shift 2
BID=com.leeo.ReboundJournal
OUT="${VIDEO_DIR:-$PWD/docs/screenshots/raw/video}"
mkdir -p "$OUT"

xcrun simctl ui "$D" appearance light
xcrun simctl status_bar "$D" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 >/dev/null 2>&1 || true

# 한 주 화면은 이번 주만 보인다. 일요일에 찍으면 월요일부터 세어 일곱 칸이 다 찬다(토요일은 일요일 시작인 언어가 그대로 찬다)
WEEK=()
[ "$(date +%u)" = 7 ] && WEEK=(-AppleFirstWeekday '{gregorian = 2;}')

for loc in "$@"; do
  lang="$loc"; [ "$loc" = "en-US" ] && lang="en"
  echo "── $loc"
  # 새로 깐다: 지난 실행의 한 번짜리 창(축하 · 할인 · 권유)이 섞이지 않게
  xcrun simctl uninstall "$D" $BID 2>/dev/null || true
  xcrun simctl install "$D" "$APP"
  xcrun simctl spawn "$D" defaults write $BID leeo.sale.snoozedUntil -date "2099-01-01 00:00:00 +0000"
  xcrun simctl spawn "$D" defaults write $BID leeo.celebration.done -array welcome tier.pro
  launch() {
    xcrun simctl launch --terminate-running-process "$D" $BID -shot "$1" -LeeoSaleOff YES \
      -AppleLanguages "($lang)" -AppleLocale "${lang//-/_}" ${WEEK[@]+"${WEEK[@]}"} >/dev/null
  }
  # 한 번 켰다 끈다. 첫 실행의 준비 동작이 녹화에 섞이지 않게 한다
  launch home; sleep 8
  xcrun simctl terminate "$D" $BID 2>/dev/null || true
  sleep 1

  DATA=$(xcrun simctl get_app_container "$D" $BID data)
  rm -f "$OUT/$loc.mov" "$OUT/$loc.t0" "$DATA/tmp/demo-t0"
  xcrun simctl io "$D" recordVideo --codec h264 --force "$OUT/$loc.mov" > "$OUT/$loc.log" 2>&1 &
  R=$!
  # 녹화가 실제로 시작된 시각을 잡는다. 앱이 적는 demo-t0 과 빼서 자막 시각의 출발점으로 쓴다
  REC=$(python3 -c "
import time
while 'Recording started' not in open('$OUT/$loc.log').read(): time.sleep(0.02)
print(time.time())")
  sleep 1.5
  launch demo
  # 앱이 뜨는 데 2~4초, 한 바퀴가 27초쯤이다. 마지막 장면을 조금 더 담는다
  sleep 34
  kill -INT $R
  wait $R 2>/dev/null || true
  rm -f "$OUT/$loc.log"
  [ -s "$DATA/tmp/demo-t0" ] || { echo "  ❌ 앱이 시연을 시작하지 않았다(demo-t0 없음)"; exit 1; }
  python3 -c "print(round(float(open('$DATA/tmp/demo-t0').read()) - $REC, 3))" > "$OUT/$loc.t0"
  echo "  녹화 $OUT/$loc.mov (홈이 뜬 시각 $(cat "$OUT/$loc.t0")초)"
done
xcrun simctl terminate "$D" $BID 2>/dev/null || true
