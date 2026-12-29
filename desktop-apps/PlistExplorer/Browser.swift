import Foundation
import AppKit
import SwiftUI
import PacificApp

struct Browser:View {
    let window:WindowSession<Document>
    var m:Document {window.model}
    var visible:[Int] {
        var result=[Int](),i=0
        while i<m.tree.rows.count {
            result.append(i)
            i=m.closed.contains(i) && m.page.query.isEmpty ? m.tree.end(i):i+1
        }
        return result
    }
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            HStack(spacing:6){
                Image(systemName:"list.bullet.rectangle").foregroundStyle(.blue)
                Text(m.name+(m.dirty || m.pending ? " •":"")).font(.headline).lineLimit(1).truncationMode(.middle)
                if m.working {ProgressView().controlSize(.small)}
                Spacer(minLength:2)
                window.button(.format)
                window.button(.expand)
                Rectangle().fill(Color.secondary.opacity(0.28)).frame(width:1,height:17).padding(.horizontal,3)
                window.button(.add)
                window.button(.remove)
                window.button(.undo)
                Rectangle().fill(Color.secondary.opacity(0.28)).frame(width:1,height:17).padding(.horizontal,3)
                window.button(.open)
                window.button(.save)
                window.button(.copy)
            }.frame(height:30)
            window.results("Find a key, type or value",items:visible,page:\.page,matching:{ i,q in
                let r=m.tree.rows[i]
                return r.key.localizedCaseInsensitiveContains(q) || r.kind.localizedCaseInsensitiveContains(q) || r.value.localizedCaseInsensitiveContains(q)
            }) { rows in
                HStack {
                    Text("Key").frame(width:310,alignment:.leading)
                    Text("Type").frame(width:112,alignment:.leading)
                    Text("Value")
                    Spacer()
                }.font(.headline).padding(.horizontal,7).padding(.vertical,5).background(Color.secondary.opacity(0.10)).cornerRadius(5)
                ScrollView {
                    VStack(alignment:.leading,spacing:1) {
                        if rows.isEmpty {Text("No matching items").foregroundStyle(.secondary).padding()}
                        ForEach(Array(rows),id:\.self) { i in line(i) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:.infinity)
            }
            Divider()
            editor
            HStack {
                PacificStatus(m.status)
                Spacer()
                Text(String(m.tree.rows.count)+" items").foregroundStyle(.secondary)
            }
        }.padding(.horizontal,12).padding(.vertical,9).disabled(m.working)
        .dropDestination(for:URL.self) {urls,_ in window.accept(urls)}
    }
    func line(_ i:Int)->some View {
        let r=m.tree.rows[i],group=r.group,closed=m.closed.contains(i)
        let value=group ? String(m.tree.children(i).count)+" items":String(r.value.prefix(240))
        return HStack(spacing:8){
            HStack(spacing:4){
                if group {
                    Button(closed ? "▸":"▾"){window.update{if closed {$0.closed.remove(i)} else {$0.closed.insert(i)}}}.buttonStyle(.plain).frame(width:19)
                } else {Text("").frame(width:19)}
                Text(r.key.isEmpty ? "(empty key)":String(r.key.prefix(140))).lineLimit(1).truncationMode(.middle)
                Spacer()
            }.padding(.leading,CGFloat(min(12,r.depth)*16)).frame(width:310,alignment:.leading)
            Text(r.kind).foregroundStyle(.secondary).frame(width:112,alignment:.leading)
            Text(value).lineLimit(1).truncationMode(.middle)
            Spacer()
        }.padding(.horizontal,7).frame(height:27)
        .background(Color.blue.opacity(i==m.selected ? 0.21:(i%2==0 ? 0.045:0)))
        .contentShape(Rectangle()).onTapGesture {
            window.update{model in
                if model.pending {model.status="Apply or revert this edit before selecting another item."}
                else {model.select(i);model.status="Selected "+String(r.key.prefix(60))}
            }
        }
    }
    var editor:some View {
        HStack(spacing:8) {
            TextField("Key",text:window.binding(\.draft.key)).textFieldStyle(.roundedBorder).disabled(!m.rename).frame(width:212)
            Picker("Type",selection:window.binding(\.draft.kind)) {
                ForEach(Document.kinds+(m.current.kind=="UID" ? ["UID"]:[]),id:\.self){Text($0).tag($0)}
            }.labelsHidden().frame(width:145)
            if m.draft.group {Text("Container").foregroundStyle(.secondary);Spacer()}
            else if m.draft.kind=="Boolean" {
                Picker("Value",selection:window.binding(\.draft.value)){
                    Text("YES").tag("YES");Text("NO").tag("NO")
                }.pickerStyle(.segmented).labelsHidden().frame(width:140)
                Spacer()
            } else {
                TextField(m.draft.kind=="Date" ? "YYYY-MM-DDThh:mm:ssZ":m.draft.kind=="Data" ? "Hexadecimal bytes":"Value",text:window.binding(\.draft.value)).textFieldStyle(.roundedBorder)
            }
            window.button(.apply)
        }
    }
}
