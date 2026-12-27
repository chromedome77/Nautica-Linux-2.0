import PacificNativeKit

var sounds=SoundSettings()

/// The host plays it on the chosen output, so the volume and Mute of the computer apply.
func hear(_ sound:InterfaceSound) {
    if let text=sounds.request(sound,focus:on("do_not_disturb")) {_=sendSetting("sound",text)}
}
func beep() {
    if let text=sounds.alertRequest {_=sendSetting("sound",text)}
}
/// Says that something didn't work, with the alert sound.
func complain(_ text:String) {
    // Some problems are found again with every frame.
    if message != text {beep()}
    message=text
}
private var levelMoved=false
/// The alert is heard at its new volume when the slider is let go.
func soundLift() {
    guard levelMoved else {return}
    levelMoved=false;beep()
}
private func alertRow(_ r:Box) {
    gpu.text("Alert sound",r.x+13,r.cy,13,ink)
    let b=Box(r.right-13-132,r.cy-13,132,26)
    card(b,6,colors.key.rgb,colors.keyline.rgb)
    if button(b,{popup("alertSounds",b.x,b.y)}) {gpu.rect(b,ink,6,0.04)}
    gpu.text(sounds.alert.title,b.x+12,b.cy,13,ink)
    symbol("fine-arrow",b.right-18,b.cy,10,ink)
}
func soundEffectRows()->[PrefSection] {
    let volumeRow=prefScale("Alert volume",sounds.level,0,100,"%"){n in
        guard n != sounds.level else {return}
        sounds.level=n
        levelMoved=true
    }
    let original=SoundSettings()
    return [("Sound Effects",[
        resettable(alertRow,sounds.alert != original.alert){sounds.alert=original.alert;beep()},
        resettable(volumeRow,sounds.level != original.level){sounds.level=original.level;beep()},
        prefSwitch("Play user interface sound effects",sounds.effects,default:original.effects){sounds.effects.toggle();hear(.drop)},
        prefSwitch("Play sound for notifications",sounds.notices,default:original.notices){sounds.notices.toggle();hear(.notice)},
        prefSwitch("Play feedback when volume is changed",sounds.feedback,default:original.feedback){sounds.feedback.toggle();hear(.volume)}])]
}
func alertSoundMenu() {
    drawMenu("alertSounds",AlertSound.allCases.map{sound in
        MenuItem(sound.title,checked:sounds.alert==sound){sounds.alert=sound;beep();nativePrefs.changed()}
    },minimum:140)
}
