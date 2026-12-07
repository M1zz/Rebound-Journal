#!/usr/bin/env python3
"""검색 결과 영상: 검색 결과 그림(make_creative_assets.py)의 폰 화면 자리에 앱 미리보기 영상을 넣는다.

사용법: python3 scripts/make_search_video.py [스토어 로케일 ...]     (없으면 영상이 있는 언어 전부)

  docs/screenshots/creative/<로케일>/search.mp4   3840x2560, 미리보기 영상과 같은 길이(15~30초), 30fps

- 글 · 바탕 · 기기 그림은 search.png 와 똑같다(같은 스크립트로 그린다). 폰 화면만 움직인다.
- 그 언어의 미리보기 영상(docs/screenshots/preview/)이 있는 언어만 만든다. 다른 언어 영상을 넣으면
  글과 화면 언어가 섞이므로, 영상이 없는 언어는 search.png 그대로 둔다.
- 검색 결과에서는 소리 없이 반복 재생된다. 무음 트랙과 bt709 색 태그는 App Store Connect 처리 실패를 막는다.
"""
import importlib.util, pathlib, re, struct, subprocess, sys, tempfile, urllib.parse

ROOT = pathlib.Path(__file__).resolve().parent.parent
PREVIEW = ROOT / "docs" / "screenshots" / "preview"
CREATIVE = ROOT / "docs" / "screenshots" / "creative"

spec = importlib.util.spec_from_file_location("creative", ROOT / "scripts" / "make_creative_assets.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

BEZEL = 46      # .phone 의 border 6 + padding 40
RADIUS = 152    # .phone img 의 border-radius


def lang_of(code):
    return code.split("-")[0]


def preview_for(locale):
    """정확한 로케일 → 같은 언어 → (영어면) 모든 언어용 한 벌. 중국어는 간체 · 번체를 가른다."""
    folders = {p.name: p for p in PREVIEW.iterdir() if p.is_dir()} if PREVIEW.exists() else {}
    def same(a, b):
        if lang_of(a) != lang_of(b):
            return False
        return lang_of(a) != "zh" or a.split("-")[1:2] == b.split("-")[1:2]
    for name in [locale] + sorted(n for n in folders if same(n, locale)):
        if name in folders:
            files = sorted(folders[name].glob("*.mp4"))
            if files:
                return files[0]
    default = PREVIEW / "app-preview.mp4"
    if lang_of(locale) == "en" and default.exists():
        return default
    return None


def app_lang(locale):
    """스토어 로케일 폴더 → make_creative_assets 의 언어 키"""
    for k in mod.SEARCH:
        if mod.STORE.get(k, k) == locale:
            return k
    # en-GB 처럼 따로 쓴 글이 없는 로케일은 그 폴더의 search.png 를 만든 같은 언어 글을 쓴다
    return locale.split("-")[0] if locale.split("-")[0] in mod.SEARCH else None


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def screen_rect(html):
    m = re.search(r'class="phone" style="left:(-?\d+)px;top:(-?\d+)px;width:(\d+)px;[^"]*"><img src="([^"]+)"', html)
    if not m:
        raise SystemExit("검색 결과 그림에서 폰을 못 찾았다")
    left, top, width, src = int(m[1]), int(m[2]), int(m[3]), m[4]
    w = width - 2 * BEZEL
    iw, ih = png_size(urllib.parse.unquote(urllib.parse.urlparse(src).path))
    h = round(w * ih / iw)
    return left + BEZEL, top + BEZEL, w - w % 2, h - h % 2


def make(locale):
    video = preview_for(locale)
    lang = app_lang(locale)
    if not video or not lang:
        return False
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="search-video-"))
    x, y, w, h = screen_rect(mod.search_html(lang))
    # 바탕: search.png 를 같은 스크립트로 새로 그린다(지금 레포의 그림과 같다)
    mod.OUT = tmp
    mod.render(lang, "search")
    bg = next(tmp.rglob("search.png"))
    # 둥근 화면 모양
    mask = tmp / "mask.png"
    r = RADIUS
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"color=white:s={w}x{h}", "-frames:v", "1",
                    "-vf", f"format=gray,geq=lum='if(gt(abs(X-{w}/2+0.5),{w}/2-{r})*gt(abs(Y-{h}/2+0.5),{h}/2-{r}),"
                           f"255*clip({r}+0.5-hypot(abs(X-{w}/2+0.5)-({w}/2-{r}),abs(Y-{h}/2+0.5)-({h}/2-{r})),0,1),255)'",
                    str(mask)], check=True)
    out = CREATIVE / locale / "search.mp4"
    # 그림 입력은 끝이 없으니 미리보기 영상 길이로 자른다
    seconds = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "format=duration",
                              "-of", "csv=p=0", str(video)], capture_output=True, text=True, check=True).stdout.strip()
    subprocess.run([
        "ffmpeg", "-v", "error", "-y",
        "-loop", "1", "-i", str(bg), "-i", str(video), "-loop", "1", "-i", str(mask),
        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
        "-filter_complex",
        f"[1:v]fps=30,scale={w}:{h}:flags=lanczos,format=yuva420p[v];[2:v]format=gray[m];"
        f"[v][m]alphamerge[s];[0:v][s]overlay={x}:{y}:shortest=1,format=yuv420p,"
        "setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709[out]",
        "-map", "[out]", "-map", "3:a", "-t", seconds,
        "-c:v", "libx264", "-preset", "medium", "-crf", "20", "-profile:v", "high", "-r", "30",
        "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
        "-c:a", "aac", "-b:a", "64k", "-movflags", "+faststart", str(out)], check=True)
    print(f"made {out.relative_to(ROOT)}  ← {video.relative_to(ROOT)}")
    return True


if __name__ == "__main__":
    locales = sys.argv[1:] or sorted(p.name for p in CREATIVE.iterdir() if p.is_dir())
    made = [l for l in locales if make(l)]
    print(f"{len(made)}개 언어: {' '.join(made)}")
