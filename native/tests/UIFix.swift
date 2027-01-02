import FoundationEssentials

@main struct UIFixTests {
    static func main() {
        let reply=#"{"answer":"Align the actions.","difficulty":"Easy","low":10,"high":20,"elements":[{"kind":"button","text":"Check","x":0,"y":15,"w":125,"h":320}]}"#
        precondition(FixProposal.parse(reply)?.estimate=="Easy   ·   10–20 min")
        for bad in [reply.replacing("125",with:"1001"),reply.replacing("125",with:"-1"),reply.replacing("320",with:"9223372036854775807"),reply.replacing("button",with:"script"),reply.replacing("Easy",with:"Unknown"),reply.replacing("20,",with:"5,"),"{}"] {
            precondition(FixProposal.parse(bad)==nil)
        }
        let review=FixPrompt(scope:"Macro",selection:"Toolbar",request:"And the spacing?")
        let history=[FixTurn(request:"Earlier",answer:String(repeating:"a",count:3400)),FixTurn(request:"Recent",answer:"Align the actions.")]
        let data=review.packet(history)!
        precondition(data.contains("Recent") && !data.contains("Earlier") && data.contains("And the spacing?"))
        precondition(FixPrompt(scope:"Micro",selection:"Field",request:String(repeating:"é",count:1800)).packet([])==nil)
    }
}
