# Собирает лёгкие шрифты со значками для веб-версии: fonts/emoji.ttf, fonts/symbols1.ttf, fonts/symbols2.ttf.
# В браузере у игры нет системных шрифтов со смайликами и знаками (← ★ ✓ …), поэтому они вшиваются в игру.
# Из шрифтов Noto (лицензия OFL 1.1, fonts/OFL.txt) берутся только те знаки, что встречаются в scripts/*.gd.
# Запуск из корня проекта, когда в тексте игры появился новый значок:
#   python tools/make_emoji_font.py NotoColorEmoji.ttf NotoSansMath-Regular.ttf NotoSansSymbols2-Regular.ttf
# Исходные шрифты: https://github.com/googlefonts/noto-emoji (тег v2.047, fonts/) и
# https://github.com/notofonts/notofonts.github.io (fonts/NotoSansMath, fonts/NotoSansSymbols2). Нужен пакет fonttools.
import glob
import sys
from fontTools import subset
from fontTools.ttLib import TTFont

OUT = ["fonts/emoji.ttf", "fonts/symbols1.ttf", "fonts/symbols2.ttf"]
# Эти знаки есть в обычном шрифте текста, отдельный шрифт им не нужен
PLAIN = {0x2013, 0x2014, 0x201C, 0x201D, 0x2026, 0xFE0F, 0x200D}

left = set()
for path in glob.glob("scripts/*.gd"):
    for ch in open(path, encoding="utf-8").read():
        if ord(ch) >= 0x2000:
            left.add(ord(ch))
left -= PLAIN
for src, out in zip(sys.argv[1:], OUT):
    take = sorted(left & set(TTFont(src, lazy=True).getBestCmap()))
    opts = subset.Options()
    opts.layout_features = ["*"] if out == OUT[0] else []
    opts.drop_tables += ["MATH"]
    opts.notdef_outline = True
    opts.glyph_names = False
    font = subset.load_font(src, opts)
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=take)
    sub.subset(font)
    subset.save_font(font, out, opts)
    left -= set(take)
    print("%s: %d" % (out, len(take)))
print("left:", " ".join("U+%04X" % c for c in sorted(left)) or "-")
