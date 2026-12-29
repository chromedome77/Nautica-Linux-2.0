"""Visual preferences are independent of the board, history and save format."""
from dataclasses import dataclass


@dataclass(frozen=True)
class Palette:
    ink: str
    note: str
    bg: str
    paper: str
    line: str
    wash: str
    accent: str
    action: str
    empty: str
    red: str
    mint: str
    pale: str
    stroke: str
    regions: tuple


@dataclass(frozen=True)
class Theme:
    name: str
    noun: str
    image: str
    symbol: str
    light: Palette
    dark: Palette
    corner: int = 16

    @property
    def object_name(self):
        article = "an" if self.noun == "alien" else "a"
        return f"{article} {self.noun}"

    def palette(self, dark):
        return self.dark if dark else self.light


THEMES = {
    "cats": Theme("Cats", "cat", "Marmalade", "paw",
        Palette("#322A41","#6B637C","#FAF9FD","#FFFFFF","#E2DDEB","#EEE8FC",
                "#7049BF","#7852CB","#DCD6E8","#F35574","#207755","#DFF5EB","#443549",
                ("#C9B6F5","#FFBE91","#9DE2C4","#FF9FB9","#FFDF82","#94D5FA",
                 "#E9ABED","#C6DE7D","#F79C85")),
        Palette("#F6F1FB","#C4BCD1","#25222F","#373341","#50495D","#423653",
                "#C3AAFF","#8864D8","#514B60","#FF6C86","#84E4C1","#254338","#352839",
                ("#AF98E2","#F6AE78","#77CBAA","#F18CA7","#F7CE69","#80BCE7",
                 "#D798DC","#ADC96B","#E98C75"))),
    "aliens": Theme("Aliens", "alien", "Aliens", "visitor",
        Palette("#152D52","#435B7E","#EDF5FF","#FCFEFF","#BFD4EA","#D1EFFD",
                "#086587","#0669AA","#C0D6EC","#EF426C","#067263","#CDF8EF","#172244",
                ("#8AA8FF","#67E4EB","#D5A0FC","#FFE36B","#99EB9A","#FF98BD",
                 "#FFA76A","#98D3FF","#CFEC65")),
        Palette("#E7F6FF","#A6BCD9","#101830","#1A2846","#334871","#143F59",
                "#5BE7F9","#146EAC","#394D74","#FF658A","#73FCD1","#163A42","#101830",
                ("#748FFF","#42D2DC","#C28AFB","#FFD57A","#7CDD97","#FC84AD",
                 "#F7966F","#72C6F9","#C1DD69")), 22),
    "abstract": Theme("Abstract", "star", "Abstract", "burst",
        Palette("#302B24","#715D50","#FAF3E6","#FFFDF5","#E5D6C0","#F9E0C8",
                "#A53C25","#B34228","#E5D5BD","#D94A30","#266D5C","#D7EAE0","#42372E",
                ("#ED9971","#ECC260","#87BCAE","#F8DFB2","#EFA8AD","#8FA7CA",
                 "#C8C78A","#D5A3D4","#AFDDED")),
        Palette("#FFF4D9","#D4BEA7","#2B2623","#3C332D","#5F5042","#5D3729",
                "#FFAC77","#B84930","#615145","#FF866F","#8EE4C7","#234038","#342A24",
                ("#DC8864","#DBAC4F","#7DAE9E","#E6CDA3","#E5989B","#859DBE",
                 "#B3B571","#C886BF","#92CAD9")), 6),
    "shapes": Theme("Shapes", "shape", "Shapes", "gem",
        Palette("#121C3B","#4F5C7D","#F4F6FC","#FFFFFF","#DCE1EF","#DFE7FF",
                "#294ADA","#264BDE","#CDD5EC","#FA5449","#067861","#DCF6F2","#27365B",
                ("#A6C4FF","#FFACAC","#FFDA6A","#A1EAD5","#CCB2FF","#FFA769",
                 "#EAA6E0","#8BDEFA","#C0DE79")),
        Palette("#F8F9FF","#AFBDD7","#171D2C","#222C43","#3A4866","#263E7A",
                "#9EBBFF","#3C5BDF","#425372","#FF7266","#88EDD9","#1C4849","#18223B",
                ("#8FB1FC","#F39595","#F5CA58","#81D6BD","#B99AFD","#F3965E",
                 "#DE89D3","#73CAEE","#B1D565")), 12),
}
