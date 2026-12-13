#!/usr/bin/env python3
"""生成 Resolve Touch 的应用图标（1024x1024 PNG）。"""
from PIL import Image, ImageDraw, ImageFilter
import os, sys

S = 2048  # 超采样
OUT = sys.argv[1] if len(sys.argv) > 1 else "Resources/AppIcon-1024.png"


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rounded_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return m


img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# 背景渐变
bg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
grad = Image.new("RGBA", (S, S))
gd = ImageDraw.Draw(grad)
top = (38, 52, 92)
bottom = (13, 19, 38)
for y in range(S):
    t = y / (S - 1)
    gd.line([(0, y), (S, y)], fill=lerp(top, bottom, t) + (255,))
mask = rounded_mask(S, int(S * 0.225))
bg.paste(grad, (0, 0), mask)

# 内高光
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
gdraw = ImageDraw.Draw(glow)
gdraw.ellipse((S * 0.02, -S * 0.35, S * 0.98, S * 0.55), fill=(120, 190, 255, 38))
glow = glow.filter(ImageFilter.GaussianBlur(S * 0.05))
bg = Image.alpha_composite(bg, Image.composite(glow, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))

d = ImageDraw.Draw(bg)

# 触控板
pad_w, pad_h = int(S * 0.60), int(S * 0.40)
pad_x = (S - pad_w) // 2
pad_y = int(S * 0.20)
pad_radius = int(S * 0.045)
d.rounded_rectangle((pad_x, pad_y, pad_x + pad_w, pad_y + pad_h),
                    radius=pad_radius, fill=(255, 255, 255, 18),
                    outline=(255, 255, 255, 120), width=max(2, S // 380))

# 触控板内微弱高光
d.rounded_rectangle((pad_x + S * 0.012, pad_y + S * 0.012, pad_x + pad_w - S * 0.012, pad_y + pad_h - S * 0.012),
                    radius=int(pad_radius * 0.8), fill=(255, 255, 255, 8))

# 双指（两个圆点）+ 向外箭头
cx, cy = S // 2, pad_y + pad_h // 2
r = int(S * 0.038)
gap = int(S * 0.105)
for sign in (-1, 1):
    x = cx + sign * gap
    d.ellipse((x - r, cy - r, x + r, cy + r), fill=(255, 255, 255, 235))

def arrow(draw, x1, y1, x2, y2, width, color):
    draw.line((x1, y1, x2, y2), fill=color, width=width)
    # 箭头头部
    import math
    ang = math.atan2(y2 - y1, x2 - x1)
    head = S * 0.025
    for off in (2.5, -2.5):
        draw.line((x2, y2, x2 - head * math.cos(ang + off), y2 - head * math.sin(ang + off)),
                  fill=color, width=width)

accent = (126, 231, 210, 255)
arrow(d, cx - gap - r * 1.5, cy, cx - gap - r * 3.4, cy, max(3, S // 300), accent)
arrow(d, cx + gap + r * 1.5, cy, cx + gap + r * 3.4, cy, max(3, S // 300), accent)

# 时间线轨道
bar_y = int(S * 0.685)
bar_h = int(S * 0.075)
bar_x1 = int(S * 0.185)
bar_x2 = int(S * 0.815)
d.rounded_rectangle((bar_x1, bar_y, bar_x2, bar_y + bar_h), radius=bar_h // 2,
                    fill=(255, 255, 255, 26), outline=(255, 255, 255, 60), width=max(2, S // 500))

# 片段块
clips = [
    (0.195, 0.375, (79, 179, 255, 255)),
    (0.395, 0.605, (126, 231, 210, 255)),
    (0.625, 0.805, (255, 196, 120, 255)),
]
inner_y = bar_y + int(bar_h * 0.18)
inner_h = int(bar_h * 0.64)
for a, b, col in clips:
    x1 = int(S * a)
    x2 = int(S * b)
    d.rounded_rectangle((x1, inner_y, x2, inner_y + inner_h), radius=inner_h // 3, fill=col)

# 播放头
play_x = int(S * 0.545)
d.rounded_rectangle((play_x - max(2, S // 600), bar_y - int(S * 0.035),
                     play_x + max(2, S // 600), bar_y + bar_h + int(S * 0.012)),
                    radius=max(2, S // 700), fill=(255, 255, 255, 235))
d.polygon([(play_x - int(S * 0.018), bar_y - int(S * 0.048)),
           (play_x + int(S * 0.018), bar_y - int(S * 0.048)),
           (play_x, bar_y - int(S * 0.020))], fill=(255, 255, 255, 235))

# 外描边，增强在浅色背景上的轮廓
outline = Image.new("RGBA", (S, S), (0, 0, 0, 0))
od = ImageDraw.Draw(outline)
od.rounded_rectangle((1, 1, S - 2, S - 2), radius=int(S * 0.225), outline=(255, 255, 255, 40),
                     width=max(2, S // 400))
bg = Image.alpha_composite(bg, outline)

bg = bg.resize((1024, 1024), Image.LANCZOS)
os.makedirs(os.path.dirname(OUT) or ".", exist_ok=True)
bg.save(OUT, "PNG")
print("icon written:", OUT)
