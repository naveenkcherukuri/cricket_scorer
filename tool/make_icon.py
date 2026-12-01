"""Original app icon in a red / black / gold palette: a cricket bat and
ball over a split background. Draws at 4x and downsamples for clean edges."""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

OUT = sys.argv[1]
S = 1024
X = 4                      # supersampling
W = S * X
RED = (209, 23, 31)
RED_DARK = (140, 10, 18)
BLACK = (14, 14, 16)
GOLD = (212, 175, 55)
GOLD_LIGHT = (245, 214, 120)
CREAM = (250, 240, 215)

def background():
    img = Image.new('RGB', (W, W), BLACK)
    d = ImageDraw.Draw(img)
    # Red top-left triangle, black bottom-right, gold stripe between.
    d.polygon([(0, 0), (W, 0), (0, W)], fill=RED)
    stripe = W * 0.07
    d.polygon([(W, 0), (W, stripe), (stripe, W), (0, W)], fill=GOLD)
    d.polygon([(W, stripe), (W, stripe * 1.6), (stripe * 1.6, W), (stripe, W)], fill=BLACK)
    # Soft vignette for depth.
    vig = Image.new('L', (W, W), 0)
    vd = ImageDraw.Draw(vig)
    vd.ellipse([-W * 0.2, -W * 0.2, W * 1.2, W * 1.2], fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(W * 0.08))
    dark = Image.new('RGB', (W, W), (0, 0, 0))
    return Image.composite(img, dark, vig)

def rotated_rect(d, cx, cy, w, h, ang, fill):
    c, s = math.cos(ang), math.sin(ang)
    pts = []
    for dx, dy in [(-w/2, -h/2), (w/2, -h/2), (w/2, h/2), (-w/2, h/2)]:
        pts.append((cx + dx * c - dy * s, cy + dx * s + dy * c))
    d.polygon(pts, fill=fill)

def foreground(scale):
    """Bat and ball, centred; `scale` < 1 keeps them in the adaptive safe zone."""
    img = Image.new('RGBA', (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = W / 2
    u = W * scale
    ang = math.radians(-40)
    # Bat: blade + handle along one axis, gold with a darker edge.
    ax, ay = -math.sin(ang), math.cos(ang)     # unit vector along the bat
    bx, by = cx - u * 0.04, cy - u * 0.02      # blade centre
    blade_l = u * 0.56
    rotated_rect(d, bx + 6 * X, by + 10 * X, u * 0.20, blade_l, ang, (0, 0, 0, 90))
    rotated_rect(d, bx, by, u * 0.20, blade_l, ang, (150, 110, 30, 255))
    rotated_rect(d, bx, by, u * 0.165, blade_l * 0.95, ang, GOLD)
    rotated_rect(d, bx - u * 0.035 * math.cos(ang), by - u * 0.035 * math.sin(ang),
                 u * 0.035, blade_l * 0.8, ang, GOLD_LIGHT)
    # Handle continues from the top of the blade (towards -axis).
    handle_l = u * 0.27
    off = blade_l / 2 + handle_l / 2 - u * 0.01
    hx, hy = bx - ax * off, by - ay * off
    rotated_rect(d, hx, hy, u * 0.07, handle_l, ang, BLACK)
    for i in range(4):  # gold grip bands
        t = (i - 1.5) * handle_l * 0.22
        rotated_rect(d, hx + ax * t, hy + ay * t, u * 0.075, u * 0.014, ang, GOLD)
    # Ball: red with a cream seam, bottom-right of the bat.
    r = u * 0.15
    bcx, bcy = cx + u * 0.19, cy + u * 0.21
    d.ellipse([bcx - r + 6 * X, bcy - r + 10 * X, bcx + r + 6 * X, bcy + r + 10 * X], fill=(0, 0, 0, 90))
    d.ellipse([bcx - r, bcy - r, bcx + r, bcy + r], fill=RED_DARK)
    d.ellipse([bcx - r * 0.93, bcy - r * 0.93, bcx + r * 0.93, bcy + r * 0.93], fill=RED)
    d.ellipse([bcx - r * 0.55, bcy - r * 0.75, bcx - r * 0.1, bcy - r * 0.35], fill=(240, 90, 90))  # shine
    seam = ImageDraw.Draw(img)
    seam.arc([bcx - r * 1.6, bcy - r * 0.95, bcx + r * 0.2, bcy + r * 0.95], -50, 50,
             fill=CREAM, width=int(r * 0.09))
    for k in range(-3, 4):  # stitches
        a = math.radians(k * 13)
        sx = bcx - r * 0.7 + math.cos(a) * r * 0.9
        sy = bcy + math.sin(a) * r * 0.95
        seam.line([sx - r * 0.09, sy, sx + r * 0.09, sy], fill=CREAM, width=int(r * 0.05))
    return img

def down(img):
    return img.resize((S, S), Image.LANCZOS)

bg = background()
full = bg.convert('RGBA')
full.alpha_composite(foreground(0.95))
down(full).convert('RGB').save(f'{OUT}/icon.png')
down(bg).save(f'{OUT}/icon_background.png')
down(foreground(0.70)).save(f'{OUT}/icon_foreground.png')
print('ok')
