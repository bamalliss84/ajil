# يولّد أيقونة آجِل وشاشة البداية لأندرويد من الخط نفسه (Tajawal Bold): «آ» أبيض على أخضر الهوية.
#   python tool/make_icons.py        (من مجلد app/ — يحتاج Pillow)
# الناتج:
#   android/app/src/main/res/mipmap-*/ic_launcher.png              أيقونة كلاسيكية (أندرويد 6–7)
#   android/app/src/main/res/mipmap-*/ic_launcher_foreground.png   مقدّمة الأيقونة المتكيفة (8+) والأيقونة أحادية اللون (13+)
#   android/app/src/main/res/drawable-*/splash_icon.png            رمز شاشة البداية
#   assets/branding/play-icon-512.png و icon-1024.png              أيقونة Google Play والأصل
# الألوان من docs/DESIGN.md (primary). عدّل هنا ثم أعد التشغيل — لا تعدّل الصور يدوياً.
import os
from PIL import Image, ImageDraw, ImageFont

GREEN = (0x0F, 0x6E, 0x56, 255)
WHITE = (255, 255, 255, 255)
GLYPH = 'آ'
HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
FONT = os.path.join(APP, 'assets', 'fonts', 'Tajawal-Bold.ttf')
RES = os.path.join(APP, 'android', 'app', 'src', 'main', 'res')
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def glyph_layer(size, glyph_height):
    """طبقة شفافة فيها «آ» أبيض بارتفاع بصري glyph_height، في المنتصف تماماً (حسب حدود الشكل لا الخط)."""
    layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    # نقيس بحجم كبير ثم نضبط الحجم حتى يطابق الارتفاع المطلوب
    probe = ImageFont.truetype(FONT, 1000)
    l, t, r, b = probe.getbbox(GLYPH)
    font = ImageFont.truetype(FONT, max(1, round(1000 * glyph_height / (b - t))))
    l, t, r, b = font.getbbox(GLYPH)
    x = (size - (r - l)) / 2 - l
    y = (size - (b - t)) / 2 - t
    ImageDraw.Draw(layer).text((x, y), GLYPH, font=font, fill=WHITE)
    return layer


def rounded_square(size, inset, radius_ratio, glyph_ratio):
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    box = size - 2 * inset
    ImageDraw.Draw(img).rounded_rectangle((inset, inset, inset + box - 1, inset + box - 1), radius=box * radius_ratio, fill=GREEN)
    return Image.alpha_composite(img, glyph_layer(size, box * glyph_ratio))


def full_square(size, glyph_ratio):
    img = Image.new('RGBA', (size, size), GREEN)
    return Image.alpha_composite(img, glyph_layer(size, size * glyph_ratio))


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    print('  ', os.path.relpath(path, APP))


def main():
    for name, d in DENSITIES.items():
        # كلاسيكية 48dp: مربع بزوايا مستديرة مثل AjilLogo داخل التطبيق (حافة 2dp)
        save(rounded_square(round(48 * d), round(2 * d), 0.22, 0.55), os.path.join(RES, f'mipmap-{name}', 'ic_launcher.png'))
        # متكيفة 108dp: الخلفية لون (@color/ic_launcher_background) والمقدّمة الحرف فقط داخل المنطقة الآمنة (66dp)
        save(glyph_layer(round(108 * d), 40 * d), os.path.join(RES, f'mipmap-{name}', 'ic_launcher_foreground.png'))
        # شاشة البداية: لوحة 288dp (أندرويد 12 يقصّها لدائرة 192dp) والحرف في وسطها
        save(glyph_layer(round(288 * d), 96 * d), os.path.join(RES, f'drawable-{name}', 'splash_icon.png'))
    branding = os.path.join(APP, 'assets', 'branding')
    # Google Play: مربع كامل بلا زوايا (المتجر يضيف القناع)
    save(full_square(512, 0.42), os.path.join(branding, 'play-icon-512.png'))
    save(full_square(1024, 0.42), os.path.join(branding, 'icon-1024.png'))


if __name__ == '__main__':
    main()
