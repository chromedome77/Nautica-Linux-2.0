import Foundation
import AppKit
import Dispatch

struct Reply:Decodable{let model,answer:String}
@MainActor extension Board{
    func attachAdvisor(){
        question.placeholderString="Ask about this package…"
        question.action=Selector { [weak self] in self?.ask() }
        addSubview(question);layout()
    }
    func ask(_ suggestion:String?=nil){
        guard !busy,!closed,let d=detail,!d.stale,d.section==Details.advisor else{return}
        let text=(suggestion ?? question.stringValue).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else{window?.makeFirstResponder(question);return}
        let request:[String:Any]=["name":d.item.name,"version":d.item.version,"scope":d.item.scope,
                                  "at":Int(d.at),"question":text,"previous":Array(turns.suffix(2))]
        guard let data=try? JSONSerialization.data(withJSONObject:request) else{return}
        busy=true;copied=false;scroll=0;hits=[];scanStart=Date()
        question.isEnabled=false;question.stringValue="";question.placeholderString="Reading this package’s report…"
        let facts=d.lines.prefix(2)
        detail?.lines=Array(facts)+[.init(text:text,style:.title,target:""),.init(text:"Asking the local model…",style:.note,target:"")]
        tick()
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Result{try helper(["--ask"],input:data) as Reply}
            DispatchQueue.main.async{ [weak self] in
                guard let self,!closed,detail?.at==d.at else{return}
                busy=false;question.isEnabled=true;scroll=0;focus="";hits=[]
                question.placeholderString="Ask a follow-up…"
                var lines=Array(facts)
                switch result{
                case .failure(let error):
                    question.stringValue=text
                    lines.append(.init(text:error.localizedDescription,style:.warning,target:""))
                case .success(let response):
                    turns.append(["question":text,"answer":response.answer,"model":response.model])
                    if turns.count>6{turns.removeFirst()}
                }
                for pair in turns.reversed(){
                    lines.append(.init(text:pair["question"]!,style:.title,target:""))
                    lines.append(.init(text:"Local AI  ·  "+pair["model"]!+"  ·  Check important claims against the report.",style:.note,target:""))
                    for line in pair["answer"]!.replacingOccurrences(of:"**",with:"").replacingOccurrences(of:"`",with:"").split(separator:"\n"){
                        lines.append(.init(text:String(line),style:.body,target:""))
                    }
                }
                detail?.lines=lines;needsDisplay=true
                window?.makeFirstResponder(question)
            }
        }
    }
}
