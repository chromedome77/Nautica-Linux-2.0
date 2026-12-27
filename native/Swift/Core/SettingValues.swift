// Reading and changing a saved setting.
import PacificNativeKit
import FoundationEssentials
import Glibc

func on(_ name:String)->Bool {prefs[name]=="1"}
func preferenceNumber(_ key:String)->Int {
    if let value=prefs[key],let number=Int(value) {return number}
    guard case .integer(let value)=nativePrefs.book.fields[key]?.value else {preconditionFailure(key)}
    return value
}
func toggle(_ name:String){prefs[name]=on(name) ? "0":"1"}
func number(_ key:String,_ fallback:Int)->Int {Int(prefs[key] ?? "") ?? fallback}
func configureInput(){
    input_settings(Int32(number("keyRate",0)),Int32(number("keyDelay",0)),on("leftHanded") ? 1:0,on("naturalScroll") ? 1:0)
}
