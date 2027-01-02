// The pipes and files that connect the desktop with the host services.
import PacificNativeKit
import FoundationEssentials
import Glibc

func readRows(_ name:String)->[[String]] {
    guard let fp=fopen(name,"r") else { return [] }
    defer { fclose(fp) }
    var buf=[CChar](repeating:0,count:2048), result=[[String]]()
    while fgets(&buf,2048,fp) != nil {
        let row=String(cString:buf).split(separator:"\n").first ?? ""
        result.append(row.split(separator:"\t",omittingEmptySubsequences:false).map(String.init))
    }
    return result
}
func sendRecord(_ service:String,_ value:String)->Bool {
    sendSetting(service,value+"\u{1e}")
}
func sendSetting(_ service:String,_ value:String)->Bool {
    let fd=open("/run/"+service+"/request",O_WRONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
    guard fd>=0 else {return false}
    defer {_=close(fd)}
    let count=value.utf8.count
    guard count>0,count<4096,value.withCString({write(fd,$0,count)})==count else {return false}
    return true
}
