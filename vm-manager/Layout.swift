import Foundation

struct Layout {
    let width,height,pad,top,bannerHeight,header,footer,gap:CGFloat
    init(_ size:CGSize){
        width=size.width;height=size.height
        let small=size.height<590
        pad=size.width<870 ? 18:28
        header=small ? 49:58
        gap=small ? 12:17
        top=header+(small ? 68:84)
        bannerHeight=min(188,max(143,round((height-510)*0.27)+143))
        footer=small ? 38:49
    }
    var banner:CGRect {CGRect(x:pad,y:top,width:width-2*pad,height:bannerHeight)}
    var list:CGRect {
        let y=banner.maxY+gap
        return CGRect(x:pad,y:y,width:floor((banner.width-gap)*0.49),height:height-footer-y)
    }
    var hardware:CGRect {CGRect(x:list.maxX+gap,y:list.minY,width:banner.maxX-list.maxX-gap,height:list.height)}
    var rowHeight:CGFloat {min(61,max(51,floor((list.height-98)/2)))}
    var capacity:Int {max(1,Int((list.height-98)/rowHeight))}
    func start(_ offset:Int,count:Int)->Int {max(0,min(offset,count-capacity))}
    func reveal(_ index:Int,offset:Int,count:Int)->Int {
        start(max(index-capacity+1,min(offset,index)),count:count)
    }
}
