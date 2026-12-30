#!/usr/bin/env python3
"""生成「提醒」应用启动图标：Android 自适应图标、各密度 PNG、SVG 源文件与预览图。

设计语义：松绿渐变底呼应主题色 #2E6F62；奶白开口圆环为固定周期网格；
琥珀金圆点代表网格上的准点触发时刻；中心对勾代表当前周期完成确认。
仅依赖 Pillow，坐标以 108x108 自适应图标视口为唯一数据源。
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
BRANDING = ROOT / "assets/branding"

# 108x108 自适应视口几何参数
CENTER = 54.0
RING_R = 26.5
RING_WIDTH = 5.5
ARC_START = -21.0
ARC_SWEEP = 312.0  # 缺口 48° 朝向右上（约 1:30 方向）
ARC_END = ARC_START + ARC_SWEEP
CHECK_POINTS = [(42.8, 54.2), (50.8, 62.6), (65.2, 44.8)]
CHECK_WIDTH = 5.8
DOT_ANGLE = -45.0
DOT_R = 4.5

CREAM = "#F5F3EA"
AMBER = "#F4B942"
BG_TOP = (52, 125, 111)  # #347D6F
BG_MID = (44, 110, 96)  # #2C6E60
BG_BOTTOM = (33, 86, 75)  # #21564B


def polar(cx, cy, r, deg):
    rad = math.radians(deg)
    return (cx + r * math.cos(rad), cy + r * math.sin(rad))


def hex_rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def gradient_bg(size):
    """竖直三段渐变，先低分辨率插值再放大以保证平滑无断层。"""
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    stops = [(0.0, BG_TOP), (0.5, BG_MID), (1.0, BG_BOTTOM)]
    for y in range(small):
        t = y / (small - 1)
        for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
            if t <= t1:
                u = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
                col = tuple(round(a + (b - a) * u) for a, b in zip(c0, c1))
                break
        for x in range(small):
            px[x, y] = col
    return img.resize((size, size), Image.Resampling.BICUBIC)


def draw_mark(draw, unit_px, cream=CREAM, dot_color=AMBER):
    """在 (54,54) 中心、unit_px 像素/单位下绘制前景标识（需已做超采样）。"""
    cx = cy = CENTER * unit_px
    r = RING_R * unit_px
    w = round(RING_WIDTH * unit_px)
    cream_rgb = hex_rgb(cream)

    # 用「线段胶囊并集」替代 arc / joint="curve"，避免粗圆弧伪影与关节缺口
    steps = 180
    arc_pts = [
        polar(cx, cy, r, ARC_START + ARC_SWEEP * i / steps) for i in range(steps + 1)
    ]
    cap_r = w / 2
    for a, b in zip(arc_pts, arc_pts[1:]):
        draw.line((a, b), fill=cream_rgb, width=w)
    for x, y in arc_pts:
        draw.ellipse((x - cap_r, y - cap_r, x + cap_r, y + cap_r), fill=cream_rgb)

    pts = [(x * unit_px, y * unit_px) for x, y in CHECK_POINTS]
    cw = round(CHECK_WIDTH * unit_px)
    half = cw / 2
    for a, b in zip(pts, pts[1:]):
        draw.line((a, b), fill=cream_rgb, width=cw)
    for x, y in pts:
        draw.ellipse((x - half, y - half, x + half, y + half), fill=cream_rgb)

    dx, dy = polar(cx, cy, r, DOT_ANGLE)
    dr = DOT_R * unit_px
    draw.ellipse(
        (dx - dr, dy - dr, dx + dr, dy + dr),
        fill=hex_rgb(dot_color) if dot_color else cream_rgb,
    )


def render_adaptive(size, bg=True, monochrome=False):
    """渲染完整 108x108 自适应画布（未裁切）。"""
    ss = 4
    big = size * ss
    if bg and not monochrome:
        img = gradient_bg(big).convert("RGBA")
    else:
        img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    if monochrome:
        draw_mark(draw, big / 108, cream="#FFFFFF", dot_color="#FFFFFF")
    else:
        draw_mark(draw, big / 108)
    return img.resize((size, size), Image.Resampling.LANCZOS)


def squircle_mask(size, radius_ratio=0.22):
    ss = 4
    m = Image.new("L", (size * ss, size * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle(
        (0, 0, size * ss - 1, size * ss - 1),
        radius=round(size * ss * radius_ratio),
        fill=255,
    )
    return m.resize((size, size), Image.Resampling.LANCZOS)


def render_legacy(size):
    """非自适应回退位图：圆角方底 + 稍大前景比例（约占宽度 64%）。"""
    full = render_adaptive(size, bg=True)
    scale = 1.18
    inner = render_adaptive(round(size * scale), bg=True)
    left = (inner.width - size) // 2
    full = inner.crop((left, left, left + size, left + size))
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(full, (0, 0), squircle_mask(size))
    return out


def write_android_resources():
    grad = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:shape="rectangle">\n'
        '    <size android:width="108dp" android:height="108dp" />\n'
        '    <gradient\n'
        '        android:type="linear"\n'
        '        android:angle="270"\n'
        '        android:startColor="#347D6F"\n'
        '        android:centerColor="#2C6E60"\n'
        '        android:endColor="#21564B" />\n'
        '</shape>\n'
    )
    (RES / "drawable/ic_launcher_background.xml").write_text(grad, encoding="utf-8")

    x0, y0 = polar(CENTER, CENTER, RING_R, ARC_START)
    x1, y1 = polar(CENTER, CENTER, RING_R, ARC_END)
    dx, dy = polar(CENTER, CENTER, RING_R, DOT_ANGLE)
    p0, p1, p2 = CHECK_POINTS
    circle_d = (
        f"M {dx - DOT_R:.3f},{dy:.3f} "
        f"A {DOT_R},{DOT_R} 0 1 1 {dx + DOT_R:.3f},{dy:.3f} "
        f"A {DOT_R},{DOT_R} 0 1 1 {dx - DOT_R:.3f},{dy:.3f} Z"
    )
    vector = f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">
    <!-- 固定周期网格（右上开口圆环） -->
    <path
        android:pathData="M {x0:.3f},{y0:.3f} A {RING_R},{RING_R} 0 1 1 {x1:.3f},{y1:.3f}"
        android:strokeColor="{CREAM}"
        android:strokeWidth="{RING_WIDTH}"
        android:strokeLineCap="round"
        android:strokeLineJoin="round"
        android:fillColor="@android:color/transparent" />
    <!-- 当前周期完成确认 -->
    <path
        android:pathData="M {p0[0]},{p0[1]} L {p1[0]},{p1[1]} L {p2[0]},{p2[1]}"
        android:strokeColor="{CREAM}"
        android:strokeWidth="{CHECK_WIDTH}"
        android:strokeLineCap="round"
        android:strokeLineJoin="round"
        android:fillColor="@android:color/transparent" />
    <!-- 网格上的准点触发时刻 -->
    <path
        android:pathData="{circle_d}"
        android:fillColor="{AMBER}" />
</vector>
'''
    (RES / "drawable/ic_launcher_foreground.xml").write_text(vector, encoding="utf-8")

    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
'''
    (anydpi / "ic_launcher.xml").write_text(adaptive, encoding="utf-8")

    densities = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for name, size in densities.items():
        render_legacy(size).save(RES / f"mipmap-{name}/ic_launcher.png", format="PNG")


def write_svg_master():
    BRANDING.mkdir(parents=True, exist_ok=True)
    x0, y0 = polar(CENTER, CENTER, RING_R, ARC_START)
    x1, y1 = polar(CENTER, CENTER, RING_R, ARC_END)
    dx, dy = polar(CENTER, CENTER, RING_R, DOT_ANGLE)
    p0, p1, p2 = CHECK_POINTS
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#347D6F"/>
      <stop offset="50%" stop-color="#2C6E60"/>
      <stop offset="100%" stop-color="#21564B"/>
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" rx="225" fill="url(#bg)"/>
  <g transform="translate(512 512) scale({1.18 * 1024 / 108:.6f}) translate(-54 -54)" fill="none" stroke-linecap="round" stroke-linejoin="round">
    <path d="M {x0:.3f},{y0:.3f} A {RING_R},{RING_R} 0 1 1 {x1:.3f},{y1:.3f}" stroke="{CREAM}" stroke-width="{RING_WIDTH}"/>
    <path d="M {p0[0]},{p0[1]} L {p1[0]},{p1[1]} L {p2[0]},{p2[1]}" stroke="{CREAM}" stroke-width="{CHECK_WIDTH}"/>
    <circle cx="{dx:.3f}" cy="{dy:.3f}" r="{DOT_R}" fill="{AMBER}" stroke="none"/>
  </g>
</svg>
'''
    (BRANDING / "ic_launcher.svg").write_text(svg, encoding="utf-8")


def font(size, bold=False):
    p = (
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
        if bold
        else "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
    )
    return ImageFont.truetype(p, size)


def circular_icon(canvas, size):
    """按 66/108 安全圆直径裁切并加圆遮罩，模拟桌面圆形启动器图标。"""
    side = round(canvas.width * (66 / 108))
    off = (canvas.width - side) // 2
    crop = canvas.crop((off, off, off + side, off + side)).resize(
        (size, size), Image.Resampling.LANCZOS
    )
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size - 1, size - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(crop, (0, 0), mask)
    return out


def squircle_from_adaptive(canvas, size, ratio=0.225):
    """按约 72/108 可见直径裁切并加圆角方形遮罩，模拟 squircle 启动器。"""
    side = round(canvas.width * (72 / 108))
    off = (canvas.width - side) // 2
    crop = canvas.crop((off, off, off + side, off + side)).resize(
        (size, size), Image.Resampling.LANCZOS
    )
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(crop, (0, 0), squircle_mask(size, ratio))
    return out


def write_preview():
    W, H = 1680, 1120
    sheet = Image.new("RGB", (W, H), "#F2F4F1")
    d = ImageDraw.Draw(sheet)
    ink = "#1C2B27"
    sub = "#52645F"

    d.text((80, 58), "提醒 · 启动图标重设计「周期回响」", font=font(44, True), fill=ink)
    d.text(
        (80, 124),
        "固定周期网格（开口圆环）  ·  准点触发时刻（琥珀金圆点）  ·  当前周期完成确认（对勾）",
        font=font(25),
        fill=sub,
    )

    adaptive = render_adaptive(1024, bg=True)
    mono = render_adaptive(1024, bg=False, monochrome=True)

    # 卡片 1：大图标 + 安全区示意
    d.rounded_rectangle((80, 200, 640, 760), radius=28, fill="#FFFFFF")
    hero = squircle_from_adaptive(adaptive, 400, 0.225)
    sheet.paste(hero, (160, 232), hero)
    d.text((240, 662), "标准圆角方形（默认推荐）", font=font(24, True), fill=ink)
    d.text((138, 706), "松绿 #2C6E60 · 奶白 #F5F3EA · 琥珀 #F4B942", font=font(20), fill=sub)

    # 卡片 2：圆形裁切与 Android 13 单色主题图标
    d.rounded_rectangle((680, 200, 1600, 540), radius=28, fill="#FFFFFF")
    circ = circular_icon(adaptive, 240)
    sheet.paste(circ, (740, 250), circ)
    d.text((740, 500), "圆形桌面裁切", font=font(22, True), fill=ink)

    theme_bg = Image.new("RGBA", (240, 240), (0, 0, 0, 0))
    side = round(mono.width * (66 / 108))
    off = (mono.width - side) // 2
    mc = mono.crop((off, off, off + side, off + side)).resize(
        (240, 240), Image.Resampling.LANCZOS
    )
    tint = Image.new("RGBA", (240, 240), (0, 0, 0, 0))
    tint.paste((44, 94, 82, 255), (0, 0), mc)
    td = ImageDraw.Draw(tint)
    # 主题图标底色圆盘
    plate = Image.new("RGBA", (240, 240), (0, 0, 0, 0))
    ImageDraw.Draw(plate).ellipse((0, 0, 239, 239), fill="#D7E8E1")
    plate.alpha_composite(tint)
    theme_bg = plate
    sheet.paste(theme_bg, (1140, 250), theme_bg)
    d.text((1126, 500), "Android 13+ 主题单色图标", font=font(22, True), fill=ink)

    # 卡片 3：小尺寸清晰度测试
    d.rounded_rectangle((680, 580, 1600, 760), radius=28, fill="#FFFFFF")
    x = 760
    for sz in (96, 72, 48):
        ic = squircle_from_adaptive(adaptive, sz, 0.225)
        sheet.paste(ic, (x, 640 - sz // 2 + 10), ic)
        d.text((x + sz // 2 - 16, 700), f"{sz}px", font=font(19), fill=sub)
        x += sz + 95
    d.text((1210, 648), "小尺寸下圆环、对勾、圆点\n三者轮廓依然清晰分离", font=font(22), fill=sub, spacing=8)

    # 底部：桌面场景模拟条（深色壁纸 + 浅色壁纸）
    d.rounded_rectangle((80, 800, 800, 1040), radius=28, fill="#24332F")
    d.text((112, 820), "深色桌面壁纸", font=font(21), fill="#CFE0D9")
    d.rounded_rectangle((880, 800, 1600, 1040), radius=28, fill="#E3EAE6")
    d.text((912, 820), "浅色桌面壁纸 · Material You 主题色", font=font(21), fill=ink)

    for x0, ic in ((140, squircle_from_adaptive(adaptive, 124, 0.225)), (440, circular_icon(adaptive, 124))):
        sheet.paste(ic, (x0, 866), ic)
        d.text((x0 + 62 - 24, 998), "提醒", font=font(20), fill="#E6EFEB")

    palettes = [("#D7E8E1", "#245A4E"), ("#DCE7F5", "#2B4E78"), ("#F1E6D2", "#7A5322")]
    for i, (plate_c, fg_c) in enumerate(palettes):
        x0 = 940 + i * 200
        side = round(mono.width * (66 / 108))
        off = (mono.width - side) // 2
        mc = mono.crop((off, off, off + side, off + side)).resize(
            (112, 112), Image.Resampling.LANCZOS
        )
        tile = Image.new("RGBA", (124, 124), (0, 0, 0, 0))
        ImageDraw.Draw(tile).ellipse((0, 0, 123, 123), fill=plate_c)
        fg_layer = Image.new("RGBA", (112, 112), (0, 0, 0, 0))
        fg_layer.paste(hex_rgb(fg_c) + (255,), (0, 0), mc)
        tile.alpha_composite(fg_layer, (6, 6))
        sheet.paste(tile, (x0, 868), tile)
        d.text((x0 + 62 - 24, 998), "提醒", font=font(20), fill=ink)

    BRANDING.mkdir(parents=True, exist_ok=True)
    sheet.save(BRANDING / "icon_preview.png", format="PNG")


def main():
    write_android_resources()
    write_svg_master()
    write_preview()
    print("图标资源与预览已生成：")
    print(f"  - {BRANDING / 'icon_preview.png'}")
    print(f"  - {BRANDING / 'ic_launcher.svg'}")
    print(f"  - {RES / 'mipmap-anydpi-v26/ic_launcher.xml'}")


if __name__ == "__main__":
    main()
