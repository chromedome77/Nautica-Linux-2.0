import Foundation
import Glibc
import SecretC

func label(_ raw: UnsafeMutablePointer<CChar>?) -> String {
    guard let raw else { return "Unnamed" }
    defer { g_free(raw) }
    return String(String(cString:raw).prefix(180)).components(separatedBy:.controlCharacters).joined(separator:" ")
}
func password() throws -> OpaquePointer {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard data.count>0,data.count<=4096,!data.contains(0),let text = String(data:data,encoding:.utf8),
          let value = secret_value_new(text,-1,"text/plain") else { throw Failure("Enter a password up to 4096 bytes.") }
    return value
}
@main struct Keyring {
    static func main() {
        let args = CommandLine.arguments
        do {
            guard args.count >= 2,let service = secret_service_get_sync(SECRET_SERVICE_LOAD_COLLECTIONS,nil,nil) else { throw Failure("The account keyring is unavailable. Check desktop access.") }
            var collections = secret_service_get_collections(service)
            var items = [Item]()
            while let node = collections {
                collections = node.pointee.next
                let collection = node.pointee.data.assumingMemoryBound(to:SecretCollection.self)
                guard secret_collection_load_items_sync(collection,nil,nil) != 0 else { throw Failure("A keyring could not be read.") }
                let group = label(secret_collection_get_label(collection))
                var entries = secret_collection_get_items(collection)
                while let entry = entries {
                    entries = entry.pointee.next
                    let obj = entry.pointee.data.assumingMemoryBound(to:SecretItem.self)
                    let item = Item(id:String(cString:itemPath(obj)),label:label(secret_item_get_label(obj)),collection:group,locked:secret_item_get_locked(obj) != 0,owned:owned(obj) != 0,modified:UInt64(secret_item_get_modified(obj)))
                    items.append(item)
                    guard args.count==4, args[2]==item.id, args[3]==String(item.modified), !item.locked else { continue }
                    if args[1]=="reveal" {
                        guard secret_item_load_secret_sync(obj,nil,nil) != 0,let value = secret_item_get_secret(obj), let text = secret_value_get_text(value), strlen(text)<=4096 else { throw Failure("This item is locked or is not a text password.") }
                        FileHandle.standardOutput.write(Data(bytes:text,count:strlen(text)))
                        return
                    }
                    if args[1]=="change",item.owned {
                        let value = try password()
                        defer { secret_value_unref(UnsafeMutableRawPointer(value)) }
                        guard secret_item_set_secret_sync(obj,value,nil,nil) != 0 else { throw Failure("Could not update this item.") }
                        return
                    }
                }
            }
            switch args[1] {
            case "list": FileHandle.standardOutput.write(try JSONEncoder().encode(items))
            case "add" where args.count==3:
                let title = args[2].trimmingCharacters(in:.whitespacesAndNewlines)
                guard !title.isEmpty,title.utf8.count<160, !items.contains(where:{$0.owned && $0.label==title}) else { throw Failure("Choose a new, short label.") }
                guard let dest = secret_collection_for_alias_sync(service,"default",SECRET_COLLECTION_NONE,nil,nil),secret_collection_get_locked(dest)==0 else { throw Failure("Unlock the default keyring first.") }
                let value = try password(), attrs = attributes()
                defer { secret_value_unref(UnsafeMutableRawPointer(value)); g_hash_table_unref(attrs) }
                pair(attrs,"application","local.nautica.Passwords")
                pair(attrs,"id",UUID().uuidString)
                guard secret_item_create_sync(dest,nil,attrs,title,value,SECRET_ITEM_CREATE_NONE,nil,nil) != nil else { throw Failure("The keyring refused this item.") }
            default: throw Failure("This item is locked, changed or owned by another app. Refresh the list.")
            }
        } catch { print(error.localizedDescription); exit(1) }
    }
}
