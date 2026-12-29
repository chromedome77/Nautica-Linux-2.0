import Foundation
import Glibc
import SwiftUI

func handOff(_ password:String,_ id:String) -> Bool {
    let path=Mailbox.root.appendingPathComponent(".connect-"+id).path
    let fd=Glibc.open(path,O_WRONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
    guard fd >= 0 else { return false }
    defer { _=Glibc.close(fd) }
    var info=stat()
    guard Glibc.fstat(fd,&info)==0,info.st_uid==getuid(),
          info.st_mode & 0o170000 == 0o010000, info.st_mode & 0o077 == 0 else { return false }
    let n=password.utf8.count
    return password.withCString { Glibc.write(fd,$0,n) == n }
}

extension Companion {
    @ViewBuilder func connectForm() -> some View {
        VStack(alignment:.leading,spacing:13) {
            heading("Connect Mara to Gmail")
            small("Separate sender and reply inbox")
            note(current?.senderAddress ?? "")
            SecureField("Google app password",text:$secret).disabled(!pending.isEmpty)
            small("Enter the 16-character app password. Mara will verify both mail services, store it in your desktop keyring and send a private Q&A invitation to your emailme inbox.")
            if !setupNotice.isEmpty { small(setupNotice) }
            HStack {
                Spacer()
                Button("Cancel") { secret=""; setup=false }.disabled(!pending.isEmpty)
                button("Connect and send",.blue) {
                    let clean=secret.replacingOccurrences(of:" ",with:"")
                    guard clean.range(of:"^[a-zA-Z0-9]{16}$",options:.regularExpression) != nil else {
                        setupNotice="Use the app password, including all 16 characters."
                        return
                    }
                    secret=clean
                    setupNotice="Connecting securely…"
                    request("connect")
                    if pending.isEmpty { secret=""; setupNotice="The watch is unavailable. Try again." }
                }
            }
        }.padding(20).frame(width:418)
    }
}
