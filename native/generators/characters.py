"""Makes characters.tsv, the table behind Emoji & Symbols. Run by hand when a new Unicode version matters, never by the build.

Emoji, their English names and keywords come from the CLDR data that GTK carries (Unicode License v3). T marks the
place of a skin tone. Names of the other characters come from Python's Unicode data.
"""
from pathlib import Path
import unicodedata

from fontTools.ttLib import TTFont
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gio, GLib, Gtk

GROUPS = {0: "Smileys & Emotion", 1: "People & Body", 3: "Animals & Nature", 4: "Food & Drink", 5: "Travel & Places",
          6: "Activities", 7: "Objects", 8: "Symbols", 9: "Flags"}
SYMBOLS = (
    ("Keyboard Signs", "⌘⌥⌃⇧⇪⇥⇤⌫⌦⏎↩⎋⏏⌤␣⇞⇟↖↘⌧⌨"),
    ("Punctuation", "–—‒‐…·•‣‧‘’‚‛“”„‟‹›«»¡¿‽⁇⁈⁉§¶†‡※‖¦′″‴‰‱ªº©®℗™℠№℮"),
    ("Currency", "$¢£¤¥€₹₽₩₪₫₺₴₦₱₲₵₡₸₿₮₭ƒ"),
    ("Mathematics", "+−±∓×÷⁄∕=≠≈≃≅≡≢<>≤≥≪≫∞√∛∜∑∏∫∬∮∂∆∇µπΩ°∝∠∟⊥∥∴∵∀∃∄∅∈∉∋⊂⊃⊆⊇∪∩∧∨¬⊕⊗ℕℤℚℝℂℓ℘ℵ"),
    ("Numbers", "½⅓⅔¼¾⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿ₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ⅠⅡⅢⅣⅤⅥⅦⅧⅨⅩⅪⅫⅬⅭⅮⅯ①②③④⑤⑥⑦⑧⑨⑩"),
    ("Arrows", "←↑→↓↔↕↖↗↘↙↚↛↞↠↢↣↦↩↪↫↬↭↰↱↲↳↴↵↶↷↺↻⇄⇅⇆⇇⇈⇉⇊⇋⇌⇐⇑⇒⇓⇔⇕⇠⇡⇢⇣⇦⇧⇨⇩➔➜➝➞➤"),
    ("Stars and Shapes", "★☆✦✧✩✪✫✬✭✮✯✰✱✲✳✴✵✶✷✸✹✻✽❖■□▪▫▬▲△▴▵▶▷▸▹►▻▼▽▾▿◀◁◂◃◄◅◆◇◈◉◊○◌◍◎●◐◑◒◓◦◯☐☑☒✓✔✕✖✗✘♠♡♢♣♤♥♦♧♩♪♫♬♭♮♯"),
    ("Greek", "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩαβγδεζηθικλμνξοπρςστυφχψω"),
    ("Accented Latin", "ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖØÙÚÛÜÝÞßàáâãäåæçèéêëìíîïðñòóôõöøùúûüýþÿĀāĂăĄąĆćĈĉĊċČčĎďĐđĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĦħĨĩĪīĬĭĮįİıĲĳĴĵĶķĹĺĻļĽľŁłŃńŅņŇňŊŋŌōŎŏŐőŒœŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŦŧŨũŪūŬŭŮůŰűŲųŴŵŶŷŸŹźŻżŽžȘșȚțẞ"),
)
FONTS = ("/usr/share/fonts/inter/Inter.ttc", "/usr/share/fonts/TTF/DejaVuSans.ttf", "/usr/share/fonts/noto/NotoSansSymbols2-Regular.ttf",
         "/usr/share/fonts/noto/NotoSansMath-Regular.ttf", "/usr/share/fonts/noto/NotoSansSymbols-Regular.ttf")


def main():
    data = Gio.resources_lookup_data("/org/gtk/libgtk/emoji/en.data", Gio.ResourceLookupFlags.NONE)
    table = GLib.Variant.new_from_bytes(GLib.VariantType("a(ausasu)"), data, False).unpack()
    lines = []
    for group, title in GROUPS.items():
        for codes, name, words, of in table:
            if of == group:
                text = " ".join("T" if c == 0 else f"{c:X}" for c in codes)
                extra = " ".join(w for w in words if w not in name.lower().split())
                lines.append(f"{title}\te\t{text}\t{name}\t{extra}")
    known = [set(TTFont(f, fontNumber=0).getBestCmap()) for f in FONTS]
    for title, characters in SYMBOLS:
        for c in dict.fromkeys(characters):
            if any(ord(c) in k for k in known):
                lines.append(f"{title}\ts\t{ord(c):X}\t{unicodedata.name(c).lower()}\t")
            else:
                print("no font:", c)
    (Path(__file__).resolve().parents[1]/"characters.tsv").write_text("\n".join(lines)+"\n")
    print(len(lines))


main()
