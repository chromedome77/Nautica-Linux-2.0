/// A new dialog gets a new generation even when it asks the same question in the same window.
public struct ControlScope: Equatable, Encodable {
    public let window,section:String
    public let generation:UInt64
    public init(_ window:String,_ section:String,generation:UInt64=0) {
        self.window=window;self.section=section;self.generation=generation
    }
}

public struct ControlID: Equatable, Encodable {
    public let scope:ControlScope,key:String
    public init(_ scope:ControlScope,_ key:String) {self.scope=scope;self.key=key}
}

/// Metadata only. The renderer owns the actions and the editor owns its contents.
public final class ControlNode: Encodable {
    public enum Role:String,Encodable {case button,checkBox,toggle,textField,passwordField,listItem,label}
    public let id:ControlID,role:Role,label:String,bounds:Box,enabled:Bool,checked:Bool?
    public let pressable:Bool
    public init(_ id:ControlID,_ role:Role,_ label:String,_ bounds:Box,enabled:Bool=true,checked:Bool?=nil,pressable:Bool=false) {
        self.pressable=pressable && enabled && (role == .button || role == .listItem)
        self.id=id;self.role=role;self.label=label;self.bounds=bounds;self.enabled=enabled;self.checked=checked
    }
}

/// One interactive scope in drawing order. Resolve a focus ID against the current frame only.
public struct ControlOrder {
    public let nodes:[ControlNode]
    private let stops:[ControlNode]
    public init(_ scope:ControlScope,_ controls:[ControlNode]) {
        nodes=controls.filter {$0.id.scope==scope && $0.bounds.w>0 && $0.bounds.h>0}
        var keys=Set<String>(),duplicates=Set<String>()
        for node in nodes where !keys.insert(node.id.key).inserted {duplicates.insert(node.id.key)}
        stops=nodes.filter {$0.role != .label && $0.enabled && !$0.id.key.isEmpty && !duplicates.contains($0.id.key)}
    }
    public func resolve(_ id:ControlID?)->ControlNode? {stops.first{$0.id==id}}
    /// A position is meaningful only in the exact snapshot that offered the action.
    public func action(at index:Int)->ControlNode? {
        guard nodes.indices.contains(index),nodes[index].pressable,resolve(nodes[index].id) === nodes[index] else {return nil}
        return nodes[index]
    }
    public func next(from id:ControlID?,backwards:Bool=false)->ControlID? {
        guard let i=stops.firstIndex(where:{$0.id==id}) else {return (backwards ? stops.last:stops.first)?.id}
        return stops[(i+(backwards ? stops.count-1:1))%stops.count].id
    }
}
