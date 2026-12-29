import Foundation

@main struct LayoutTest {
    static func main(){
        for height in 516...960 {
            let l=Layout(CGSize(width:760,height:height))
            precondition(l.list.maxX+l.gap==l.hardware.minX && l.hardware.maxX==l.banner.maxX)
            precondition(l.capacity>=2)
            precondition(47+CGFloat(l.capacity)*l.rowHeight<=l.list.height-49)
            for count in [2,3,8,17] {
                var offset=0
                for index in Array(0..<count)+(0..<count).reversed() {
                    offset=l.reveal(index,offset:offset,count:count)
                    precondition(offset>=0 && offset<=max(0,count-l.capacity))
                    precondition((offset..<(offset+l.capacity)).contains(index))
                }
                precondition(l.start(100,count:count)==max(0,count-l.capacity))
                precondition(l.start(-1,count:count)==0)
            }
        }
    }
}
