#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""앱 미리보기 영상: 녹화 원본에 자막과 끝 화면을 입혀 제출 규격(886x1920, 15~30초)으로 만든다.

사용법: python3 scripts/make_preview_video.py <스토어 로케일> [--out 결과.mp4]
  원본  docs/screenshots/raw/video/<언어>.mov · <언어>.t0   (scripts/take_demo_video.sh 가 녹화한다, VIDEO_DIR 로 바꿀 수 있다)
  결과  docs/screenshots/preview/<스토어 로케일>/app-preview.mp4   (DeployBar 가 여기서 읽어 올린다)
        en-US 는 폴더 없이 docs/screenshots/preview/app-preview.mp4 — 제 영상이 없는 모든 언어가 이것을 쓴다

앱은 `-shot demo` 로 켜지면 정해 둔 시각에 스스로 움직인다(Mochimo/Services/ScreenshotMode.swift 의 MochiDemo).
첫 화면이 뜬 순간을 앱이 적어 두고(<언어>.t0), 자막은 그 순간부터 **장면이 바뀌는 시각**에 놓는다.
시연 시각을 바꾸면 아래 SCENES 도 같이 바꾼다.

⚠️ 시뮬레이터가 바쁘면 화면은 앱이 바꾼 시각보다 0.5~1.5초 늦게 바뀐다. 그래서 자막은 예정 시각에 두지 않고,
   예정 시각 뒤에서 화면이 실제로 크게 바뀐 첫 순간을 녹화본에서 찾아 거기에 맞춘다(snap).
⚠️ 녹화는 화면이 바뀔 때만 프레임을 쓴다(가변 프레임). 그런 .mov 는 `-ss` 로 찾아가면 1초쯤 어긋나므로,
   먼저 고정 30fps 중간본으로 풀어 두고 찾기 · 자르기를 모두 그 위에서 한다. 마지막 장면이 멈춰 있으면
   원본이 그 앞에서 끝나므로 중간본에서 마지막 프레임을 늘려 둔다.

자막은 ffmpeg 의 drawtext 로 쓰지 않는다. 태국어처럼 글자를 조합하는 언어가 깨진다.
스크린샷 헤드라인과 같은 길(HTML, 헤드리스 Chrome)로 그려 투명 PNG 로 얹는다.
"""
import os, pathlib, subprocess, sys, tempfile

import numpy as np

LANG = sys.argv[1] if len(sys.argv) > 1 else "ko"
ROOT = pathlib.Path(__file__).resolve().parent.parent
# 스토어 로케일
STORE = {"es": "es-ES"}.get(LANG, LANG)
RAW = pathlib.Path(os.environ.get("VIDEO_DIR", ROOT / "docs" / "screenshots" / "raw" / "video"))
SRC, T0 = RAW / f"{LANG}.mov", RAW / f"{LANG}.t0"
PREVIEW = ROOT / "docs" / "screenshots" / "preview"
OUT = (pathlib.Path(sys.argv[sys.argv.index("--out") + 1]) if "--out" in sys.argv
       else PREVIEW / "app-preview.mp4" if LANG == "en-US"   # 영어는 모든 언어의 공용 영상
       else PREVIEW / STORE / "app-preview.mp4")
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
W, H = 886, 1920

# 장면이 바뀌는 시각(홈이 뜬 뒤 초). MochiDemo.timeline 과 맞춘다:
# 홈 0 · 대화 4.5 (답 적어 보내기 · 기분 고르기 · 함께 기뻐하기) · 지나온 길 23.0
SCENES = [0.0, 4.5, 23.0]
# 장면이 바뀐 뒤 잘라 낼 길이. 대화는 첫 말풍선이 다 쳐질 때까지 화면이 거의 비고,
# 지나온 길은 시트가 올라오는 동안 비운 홈이 비친다. 그 틈은 건너뛰고 곧장 이어 붙인다.
SKIP = [0.0, 2.3, 0.6]
LAST_HOLD = 3.3          # 마지막 장면이 실제로 바뀐 뒤 보여 줄 길이
# 글이 짧은 언어는 대화가 일찍 끝나 마무리 카드가 몇 초씩 멈춰 있다(중국어 8초). 자동 재생에서 멈춘 화면은
# 보는 사람을 놓치므로, 이 언어들은 장면 안에서 멈춘 구간을 STILL_KEEP 초만 남긴다. 언어마다 길이가 달라진다.
# 먼저 만든 영어 · 일본어 · 스페인어는 승인한 그대로 둔다.
TRIM_STILL = LANG not in {"en-US", "ja", "es"}
STILL_KEEP = 1.5
END_CARD = 2.2
MIN_TOTAL = 15.4         # App Store 는 15초 미만을 받지 않는다. 장면이 짧게 잡히면 끝 화면을 늘린다

# 장면마다 한 줄 + 끝 화면(이름, 부제). 스토어 스크린샷 헤드라인(scripts/marketing_captions.json)과 같은 이야기를
# 영상 한 줄로. 화면에 실제로 보이는 것만 말한다. 언어마다 따로 쓴다(기계번역 금지).
COPY = {
    "en-US": ["Your mochi friend speaks first",
              "It cheers the days you made it",
              "Your week as seven little mochi",
              ("Mochimo", "Reflect with a squishy friend")],
    "ko": ["모찌 친구가 먼저 말을 걸어요",
           "해낸 날엔 함께 기뻐해요",
           "한 주가 찹쌀떡 일곱 개로",
           ("모찌모", "말랑한 친구와 쓰는 감정 일기")],
    "zh-Hans": ["麻薯小伙伴会先找你聊",
                "做到的日子，它陪你一起开心",
                "一周变成七个小麻薯",
                ("Mochimo", "和软糯小伙伴一起写心情日记")],
    "ja": ["おもちが先に声をかけてくれる",
           "できた日は、いっしょに喜んでくれる",
           "1週間が、おもち7つに",
           ("Mochimo", "もちもちの友だちと書く気分日記")],
    "es": ["Tu amigo mochi te habla primero",
           "Celebra contigo cada logro",
           # 스페인은 주가 월요일에 시작해 토요일에 찍으면 일요일 칸이 빈다. '일곱 개' 라고 하지 않는다
           "Cada día de tu semana, un mochi",
           ("Mochimo", "Tu diario de emociones más blandito")],
    "de": ["Dein Mochi-Freund fragt zuerst",
           "Er freut sich mit, wenn es klappt",
           "Deine Woche als sieben Mochis",
           ("Mochimo", "Tagebuch mit knuddeligem Freund")],
    "fr": ["Votre ami mochi parle le premier",
           "Il fête chaque réussite avec vous",
           "Votre semaine en sept petits mochis",
           ("Mochimo", "Un ami moelleux à qui parler")],
    "it": ["Il tuo amico mochi parla per primo",
           "Festeggia con te ogni traguardo",
           "La tua settimana in sette mochi",
           ("Mochimo", "Parla con un amico morbidoso")],
    "pt-BR": ["Seu amigo mochi fala primeiro",
              "Comemora com você cada conquista",
              "Sua semana em sete mochis",
              ("Mochimo", "Converse com um amigo fofinho")],
    "ru": ["Друг-моти начнёт разговор первым",
           "Радуется с вами в удачные дни",
           "Ваша неделя в семи моти",
           ("Mochimo", "Разбор дня с мягким другом")],
    "th": ["เพื่อนโมจิทักก่อนเสมอ",
           "วันที่ทำได้ ก็ดีใจไปด้วยกัน",
           "ทั้งสัปดาห์เป็นโมจิเจ็ดลูก",
           ("Mochimo", "คุยกับเพื่อนโมจินุ่มนิ่ม")],
    "vi": ["Bạn mochi luôn mở lời trước",
           "Cùng bạn vui những ngày làm được",
           "Một tuần là bảy viên mochi",
           ("Mochimo", "Nhìn lại ngày cùng bé mochi")],
    "zh-Hant": ["麻糬小夥伴會先開口",
                "做到的日子，陪你一起開心",
                "一週時光，化作七顆麻糬",
                ("Mochimo", "和軟Q麻糬好友一起回顧每一天")],
    "cs": ["Mochi kamarád promluví první",
           "Raduje se s vámi, když se daří",
           "Váš týden jako sedm mochi",
           ("Mochimo", "Den s měkoučkým kamarádem")],
    "da": ["Din mochi-ven taler først",
           "Glæder sig med dig, når det lykkes",
           "Din uge som syv små mochi",
           ("Mochimo", "Se tilbage med en blød ven")],
    "el": ["Ο φίλος σου mochi μιλά πρώτος",
           "Χαίρεται μαζί σου για κάθε βήμα",
           "Η εβδομάδα σου σε επτά mochi",
           ("Mochimo", "Κουβέντα με έναν αφράτο φίλο")],
    "fi": ["Mochi-ystävä puhuu ensin",
           "Iloitsee kanssasi, kun onnistut",
           "Viikkosi seitsemänä mochina",
           ("Mochimo", "Päivä pehmeän ystävän kanssa")],
    "id": ["Teman mochi menyapa lebih dulu",
           "Ikut senang saat Anda berhasil",
           "Seminggu jadi tujuh mochi mungil",
           ("Mochimo", "Ngobrol dengan teman mochi")],
    "nb": ["Mochi-vennen snakker først",
           "Gleder seg med deg når det lykkes",
           "Uka di som sju små mochi",
           ("Mochimo", "Se tilbake med en myk venn")],
    "nl": ["Uw mochivriendje praat als eerste",
           "Viert elk succes met u mee",
           "Uw week als zeven mochi's",
           ("Mochimo", "Terugblik met een zacht maatje")],
    "pl": ["Przyjaciel mochi pyta pierwszy",
           "Cieszy się z tobą w udane dni",
           "Twój tydzień w siedmiu mochi",
           ("Mochimo", "Dzień z mięciutkim kumplem")],
    "sv": ["Din mochivän pratar först",
           "Gläds med dig när det går vägen",
           "Din vecka som sju små mochi",
           ("Mochimo", "Se tillbaka med en mjuk vän")],
    "tr": ["Mochi dostunuz ilk o konuşur",
           "Başardığınızda sizinle sevinir",
           "Haftanız yedi küçük mochi",
           ("Mochimo", "Yumuşacık bir dostla sohbet")],
    "ar": ["صديقك الموتشي يبدأ الحديث أولًا",
           "يفرح معك بالأيام التي نجحت فيها",
           "أسبوعك في سبع قطع موتشي",
           ("Mochimo", "راجع يومك مع صديق طريّ ولطيف")],
}

# 자막 띠: 상태 막대 아래 머리 줄(제목 · 단추) 자리를 덮는다
BAND_TOP, BAND_HEIGHT = 100, 160
BAND_BG, BAND_FG = "#FFF8F0", "#3A2A20"


def to_cfr(dst: pathlib.Path):
    """원본을 제출 크기 · 고정 30fps 로 푼다. 6.9" 녹화(1320x2868)는 위아래 4픽셀씩 덜어 886x1920 비율로."""
    # ⚠️ 시뮬레이터 녹화는 DTS 가 뒤엉켜 있다. 그대로 읽으면 ffmpeg 가 프레임 시각을 몇 초씩 당겨 버린다(+igndts)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-fflags", "+igndts", "-i", str(SRC), "-vf",
                    f"crop=1320:2860:0:4,scale={W}:{H},fps=30,tpad=stop_mode=clone:stop_duration=30",
                    "-an", "-c:v", "libx264", "-preset", "veryfast", "-crf", "12", "-pix_fmt", "yuv420p", str(dst)],
                   check=True)


def gray_frames(cfr: pathlib.Path, a: float, dur: float, fps: int = 20):
    """중간본 a 초부터 dur 초를 작은 흑백 프레임으로."""
    w, h = 110, 238
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{max(a, 0):.3f}", "-t", f"{dur:.3f}", "-i", str(cfr),
                          "-vf", f"fps={fps},scale={w}:{h},format=gray", "-f", "rawvideo", "-"],
                         capture_output=True, check=True).stdout
    n = len(raw) // (w * h)
    return [np.frombuffer(raw[i * w * h:(i + 1) * w * h], np.uint8).astype(float).reshape(h, w) for i in range(n)]


def first_screen(cfr: pathlib.Path, t0: float) -> float:
    """앱의 첫 화면이 보인 시각: 런치 화면(한 가지 색) 뒤 처음으로 내용이 있는 프레임."""
    # 그리기 시작한 한 프레임에 속지 않게, 내용이 있는 프레임이 0.2초 이어진 첫 순간을 고른다
    # 앱이 빨리 뜨면 찾기 시작점에 아직 홈 화면이 보인다. 홈 화면도 '내용' 이라 런치 화면을 지난 뒤부터 찾는다
    a = max(t0 - 1.0, 0)
    frames = gray_frames(cfr, a, 6.0)
    blank = next((i for i, f in enumerate(frames) if f[40:200].std() <= 6), 0)
    for i in range(blank, len(frames) - 4):
        if all(f[40:200].std() > 6 for f in frames[i:i + 4]):
            return a + i / 20
    return t0


def snap(cfr: pathlib.Path, t: float) -> float:
    """예정 시각 t 뒤에서 화면이 크게 바뀌기 시작한 첫 순간. 못 찾으면 t."""
    frames = gray_frames(cfr, t - 0.2, 3.0)
    for i in range(1, len(frames)):
        if np.abs(frames[i] - frames[0]).mean() > 4.0:
            return t - 0.2 + (i - 1) / 20
    return t


def still_runs(cfr: pathlib.Path, a: float, b: float, min_len: float):
    """a~b 초에서 화면(머리 줄 · 모찌 아래)이 min_len 초 넘게 멈춘 구간들 [(시작, 끝)]."""
    fps = 10
    frames = [f[60:] for f in gray_frames(cfr, a, b - a, fps=fps)]
    runs, s0 = [], None
    for i in range(1, len(frames) + 1):
        still = i < len(frames) and np.abs(frames[i] - frames[i - 1]).mean() < 0.1
        if still and s0 is None:
            s0 = i - 1
        elif not still and s0 is not None:
            if (i - 1 - s0) / fps >= min_len:
                runs.append((a + s0 / fps, a + (i - 1) / fps))
            s0 = None
    return runs


def drop_still(cfr: pathlib.Path, a: float, b: float):
    """한 장면 a~b 를 멈춘 구간마다 STILL_KEEP 초만 남기고 나눈 조각들."""
    out = []
    for s, e in still_runs(cfr, a, b, STILL_KEEP + 0.3):
        out.append((a, s + STILL_KEEP))
        a = e
    return out + [(a, b)] if b - a > 0.05 else out


def render(html: str, out: pathlib.Path):
    with tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, encoding="utf-8") as f:
        f.write(html)
    # ⚠️ 가끔 아무것도 안 그리고 끝나거나(종료 코드 2) 멈춘다. 1분씩 세 번까지 한다.
    #    새 프로필(--user-data-dir)을 주면 첫 실행 준비에서 멈추므로 주지 않는다.
    for _ in range(3):
        try:
            r = subprocess.run([CHROME, "--headless=new", f"--screenshot={out}", f"--window-size={W},{H}",
                                "--hide-scrollbars", "--default-background-color=00000000",
                                "--force-device-scale-factor=1", f"file://{f.name}"],
                               capture_output=True, timeout=60)
        except subprocess.TimeoutExpired:
            continue
        if r.returncode == 0 and out.exists():
            return
    raise SystemExit("Chrome 이 자막을 그리지 못했다")


BASE_CSS = f"""
html, body {{ margin:0; width:{W}px; height:{H}px; background:transparent; overflow:hidden;
  font-family:-apple-system, "Apple SD Gothic Neo", "Hiragino Sans", "PingFang SC", "Thonburi", sans-serif; }}
:lang(ko) .line {{ word-break:keep-all; }}
"""
# ⚠️ 헤드리스 Chrome 은 -apple-system 을 못 찾아 다음 글꼴(Apple SD Gothic Neo)로 그린다. 거기엔 á · ñ 같은 악센트 글자가
#    없어 그 글자만 다른 글꼴로 튀고, 한자 · 가나도 한국어 모양으로 섞인다. 언어마다 그 언어 글꼴을 앞에 둔다(영어 · 한국어는 그대로).
LEAD_FONT = {"ja": "Hiragino Sans", "zh-Hans": "PingFang SC", "zh-Hant": "PingFang TC", "th": "Thonburi", "ar": "Geeza Pro"}.get(
    LANG, None if LANG in ("en-US", "ko") else "Helvetica Neue")
if LEAD_FONT:
    BASE_CSS += f'html, body {{ font-family:"{LEAD_FONT}", sans-serif; }}\n'
if LANG == "ar":      # 오른쪽부터 쓰고, 자간을 주면 이어 쓰는 글자가 끊긴다
    BASE_CSS += "html, body { direction:rtl; } .line, .name { letter-spacing:0 !important; }\n"


def caption_html(line: str) -> str:
    # 한 줄에 들어가게 글자 크기를 고른다(라틴 문자는 한 글자가 한글의 절반 남짓). 넘치면 두 줄로 고르게 나눈다
    # 일본어 · 중국어는 띄어 쓰지 않아 넘치면 낱말 가운데서 끊긴다. 한 글자를 꼭 1em 으로 잡아 한 줄에 들어가게 한다
    wide = LANG in ("ko", "ja", "zh-Hans", "zh-Hant")
    size = int(max(42, min(54, 780 / (len(line) * (1.0 if wide else 0.54)))))
    return f"""<html lang="{LANG}"><head><meta charset="utf-8"><style>{BASE_CSS}
.band {{ position:absolute; left:0; right:0; top:{BAND_TOP}px; height:{BAND_HEIGHT}px; background:{BAND_BG};
  display:flex; align-items:center; justify-content:center; padding:0 48px; box-shadow:0 8px 24px rgba(0,0,0,0.08); }}
.line {{ color:{BAND_FG}; font-size:{size}px; font-weight:800; letter-spacing:-0.5px; text-align:center; line-height:1.2; text-wrap:balance; }}
</style></head><body><div class="band"><div class="line">{line}</div></div></body></html>"""


def end_html(name: str, line: str) -> str:
    return f"""<html lang="{LANG}"><head><meta charset="utf-8"><style>{BASE_CSS}
body {{ background:rgba(58,42,32,0.94); }}
.box {{ position:absolute; left:0; right:0; top:780px; text-align:center; padding:0 60px; }}
.name {{ color:#fff; font-size:96px; font-weight:800; letter-spacing:-1px; }}
.line {{ color:#b9b2a8; font-size:40px; font-weight:600; margin-top:30px; }}
</style></head><body><div class="box"><div class="name">{name}</div>
<div class="line">{line}</div></div></body></html>"""


def main():
    if LANG not in COPY:
        raise SystemExit(f"모르는 언어: {LANG} (아는 것: {', '.join(COPY)})")
    if not SRC.exists() or not T0.exists():
        raise SystemExit(f"원본이 없다: {SRC} (scripts/take_demo_video.sh <UDID> <앱> {LANG})")
    t0 = float(T0.read_text())
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as d:
        d = pathlib.Path(d)
        cfr = d / "cfr.mp4"
        to_cfr(cfr)
        # 장면 시각은 첫 화면이 보인 순간부터 센다(앱이 적은 시각과 화면 사이에도 틈이 있다)
        start = first_screen(cfr, t0)
        cuts = [start] + [snap(cfr, start + s) for s in SCENES[1:]]
        scenes = [(c + k, e) for c, k, e in zip(cuts, SKIP, cuts[1:] + [cuts[-1] + SKIP[-1] + LAST_HOLD])]
        # 장면마다 조각 하나. 멈춘 구간을 덜어 내는 언어는 장면 하나가 여러 조각이 된다(마지막 장면은 그대로)
        groups = [drop_still(cfr, a, b) if TRIM_STILL and i < len(scenes) - 1 else [(a, b)]
                  for i, (a, b) in enumerate(scenes)]
        pieces = [p for g in groups for p in g]
        marks, clip = [], 0.0
        for g in groups:
            marks.append(clip)
            clip += sum(b - a for a, b in g)
        total = max(clip + END_CARD, MIN_TOTAL)
        spans = list(zip(marks, marks[1:] + [clip]))
        print(f"🎬 [{LANG}] 앱이 뜬 시각 {t0:.2f}s · 첫 화면 {start:.2f}s · 장면 " +
              " / ".join(f"{m:.1f}" for m in marks) + f" · 결과 {total:.1f}s")

        caps = COPY[LANG]
        for i, line in enumerate(caps[:-1]):
            render(caption_html(line), d / f"c{i}.png")
        render(end_html(*caps[-1]), d / "end.png")

        inputs = ["-i", str(cfr)]
        fc = [f"[0:v]split={len(pieces)}" + "".join(f"[s{i}]" for i in range(len(pieces)))]
        fc += [f"[s{i}]trim=start={a:.3f}:end={b:.3f},setpts=PTS-STARTPTS[p{i}]" for i, (a, b) in enumerate(pieces)]
        fc.append("".join(f"[p{i}]" for i in range(len(pieces))) + f"concat=n={len(pieces)}:v=1:a=0,"
                  f"tpad=stop_mode=clone:stop_duration={total - clip:.3f}[v0]")
        last = "v0"
        # 마지막 자막은 끝 화면 밑에 깔려 같이 흐려지게 끝까지 둔다(먼저 사라지면 제목 줄이 한 번 비친다)
        spans[-1] = (spans[-1][0], total)
        overlays = [(d / f"c{i}.png", a, b) for i, (a, b) in enumerate(spans)] + [(d / "end.png", clip, None)]
        for n, (png, a, b) in enumerate(overlays, start=1):
            inputs += ["-loop", "1", "-t", f"{total:.3f}", "-i", str(png)]
            # 자막 띠는 갈아 끼우기만 한다(띠가 흐려졌다 나타나면 그 틈에 제목 줄이 깜빡인다). 끝 화면만 천천히 덮는다
            # 구간은 [a, b) 로 이어 붙인다. trim 으로 자르면 경계에서 한 프레임씩 띠가 빠져 깜빡인다
            if b is not None:
                fc.append(f"[{n}:v]format=rgba[o{n}]")
                fc.append(f"[{last}][o{n}]overlay=0:0:shortest=0:enable='gte(t,{a:.3f})*lt(t,{b:.3f})'[v{n}]")
            else:
                fc.append(f"[{n}:v]format=rgba,fade=t=in:st={a:.3f}:d=0.35:alpha=1[o{n}]")
                fc.append(f"[{last}][o{n}]overlay=0:0:shortest=0[v{n}]")
            last = f"v{n}"
        # ⚠️ App Store Connect 는 색 공간 태그가 sRGB 면 "손상된 파일" 로 돌려보낸다. 소리 트랙이 없어도 그렇다
        fc.append(f"[{last}]format=yuv420p,setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709[out]")
        n_audio = len(overlays) + 1
        cmd = (["ffmpeg", "-v", "error", "-y"] + inputs +
               ["-f", "lavfi", "-t", f"{total:.3f}", "-i", "anullsrc=r=44100:cl=stereo",
                "-filter_complex", ";".join(fc), "-map", "[out]", "-map", f"{n_audio}:a",
                "-t", f"{total:.3f}", "-c:v", "libx264", "-profile:v", "high", "-crf", "18",
                "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
                "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", str(OUT)])
        subprocess.run(cmd, check=True)
    print(f"✅ {OUT}")


if __name__ == "__main__":
    main()
