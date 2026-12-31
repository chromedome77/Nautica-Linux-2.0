import PacificNativeKit

/// Windows that take the colors of the chat theme.
let chatWindows:Set<String>=["assistant","aibrief","aifigure"]

/// Nautica AI's colors. The names are those of aiTheme in PreferenceDefaults.plist. tests/test_chat_themes.py measures every pair of text and surface.
struct ChatTheme {
    let tone:Tone?,mine,reply,code:Int
    private static let book:[String:(mine:Int,dark:(Tone,Int),light:(Tone,Int))]=[
        "Harbor":(0x1f63c6,(Tone(0x0f1b2d,0x14233a,0x1b2d47,0x2a4264,0x3f5c86,0x2b4263,0xa9bad0),0x8ad6ff),
                  (Tone(0xf1f6fc,0xe5eef8,0xffffff,0xffffff,0xb9cce2,0xcfdded,0x4f6178),0x0b5a94)),
        "Lagoon":(0x0f727c,(Tone(0x0c2024,0x112a2f,0x17363c,0x245058,0x38707a,0x244b52,0xa6c5c8),0x7fe3d4),
                  (Tone(0xeff9f8,0xe0f1f0,0xffffff,0xffffff,0xaed0cf,0xc7e0df,0x466364),0x0a6660)),
        "Pine":(0x2a7447,(Tone(0x111d16,0x17271d,0x203528,0x2f4f3b,0x467155,0x2e4a38,0xafc7b6),0xc4e38a),
                (Tone(0xf2f9f4,0xe4f0e8,0xffffff,0xffffff,0xb4cfbc,0xcddfd3,0x4d6355),0x40650a)),
        "Dusk":(0x7b4bc4,(Tone(0x1b1529,0x241c37,0x2f2547,0x46386a,0x64528f,0x413461,0xbfb4d4),0xf5b0dd),
                (Tone(0xf8f4fd,0xeee7f9,0xffffff,0xffffff,0xcbbce4,0xddd2ef,0x605476),0x9a2f7c)),
        "Ember":(0xa84c18,(Tone(0x21170f,0x2c1f15,0x3a2a1d,0x57402d,0x795b42,0x503b2a,0xd1bba7),0xffc27a),
                 (Tone(0xfcf6ef,0xf5eadd,0xffffff,0xffffff,0xdac3ab,0xe7d6c4,0x6e5a47),0x8a4a00)),
    ]
    /// Graphite is the desktop's own gray. The person's messages take the accent there, dark enough for white text.
    init(_ name:String,dark:Bool) {
        if let row=Self.book[name] {
            let (tone,code)=dark ? row.dark:row.light
            self.tone=tone;mine=row.mine;reply=tone.surface;self.code=code
        } else {
            let plain=Palette(dark:dark)
            var bubble=plain.accent(prefs["accent"] ?? "blue")
            while MenuColors.ratio(0xffffff,bubble)<4.6 {bubble=blend(bubble,0,0.06)}
            tone=nil;mine=bubble;reply=blend(plain.pane.rgb,plain.text.rgb,0.045);code=dark ? 0xc0adff:0x6040a2
        }
    }
    private static var field:PreferenceField? {nativePrefs.book.fields["aiTheme"]}
    static var names:[String] {field?.names ?? []}
    static var chosen:String {prefs["aiTheme"] ?? field.map{PreferenceField.text($0.value)} ?? ""}
    static var current:ChatTheme {ChatTheme(chosen,dark:dark)}
}

let chatThemes:PrefRow={row in
    let names=ChatTheme.names,chosen=ChatTheme.chosen,w=(row.w-20)/max(1,names.count)
    for (i,name) in names.enumerated() {
        let cell=Box(row.x+10+w*i+3,row.y+4,w-6,row.h-8),on=name==chosen,theme=ChatTheme(name,dark:dark)
        let page=Palette(dark:dark,tone:theme.tone)
        let over=button(cell){prefs["aiTheme"]=name}
        gpu.rect(cell,page.pane.rgb,7)
        gpu.outline(cell,7,on ? tint:over ? muted:page.line.rgb,1)
        if on {gpu.outline(cell.inset(1),6,tint,1)}
        gpu.rect(Box(cell.x+8,cell.cy-6,12,12),theme.mine,6)
        gpu.text(gpu.fitted(name,cell.w-30,12),cell.x+25,cell.cy,12,page.text.rgb,face:on ? .semibold:.medium)
    }
}
