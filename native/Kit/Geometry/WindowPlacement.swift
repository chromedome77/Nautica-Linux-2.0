extension DesktopLayout {
    /// Keep a strip of each title reachable, even when another window comes forward.
    /// Try the usual cascade first, then wrap around the work area.
    public static func opening(_ size:Box,in work:Box,among windows:[Box],minimum:(Int,Int))->Box {
        let step=Metric.titleHeight+gripOutside,stripWidth=88
        // On a narrow screen the first window can otherwise occupy the entire work area.
        let margin=windows.isEmpty && size.w>=work.w ? 2*stripWidth:0
        let w=min(work.w,size.w,max(minimum.0,work.w-margin)),h=min(work.h,size.h)
        let center=Box(work.x+(work.w-w)/2,work.y+(work.h-h)/2,w,h)
        guard let front=windows.last else {return center}

        func handles(_ b:Box)->[Box] {
            let width=min(b.w,stripWidth)
            return [b.x,b.cx-width/2,b.right-width].map{Box($0,b.y,width,min(b.h,step))}
        }
        func exposed(_ strip:Box,_ b:Box)->Bool {
            strip.right<=b.x || strip.x>=b.right || strip.bottom<=b.y || strip.y>=b.bottom
        }
        // Only count title strips still exposed after earlier windows overlap.
        let free=windows.indices.map{i in
            handles(windows[i]).filter{strip in windows.indices.allSatisfy{$0==i || exposed(strip,windows[$0])}}
        }
        var best=center,score=(-1,-1,-1,-1)
        func tryFrame(_ box:Box) {
            let b=constrained(box,to:work)
            let retained=free.filter{$0.contains{exposed($0,b)}}.count
            let reachable=handles(b).contains{strip in windows.allSatisfy{exposed(strip,$0)}}
            let next=(retained,reachable ? 1:0,windows.contains(b) ? 0:1,b.h)
            if next>score {score=next;best=b}
        }
        let xs=[front.x+stripWidth+24,front.x-stripWidth-24,center.x,work.x,work.right-w]
        for y in [front.y+step,front.y-step,center.y,work.y,work.bottom-h] {
            for x in xs {tryFrame(Box(x,y,w,h))}
        }
        // A taller window can cover a smaller one even against the bottom edge.
        if score.0<free.filter({!$0.isEmpty}).count {
            let y=(windows.map(\.y).max() ?? front.y)+step
            let room=work.bottom-y
            if room>=minimum.1 && room<h {
                for x in xs {tryFrame(Box(x,y,w,room))}
            }
        }
        return best
    }
}
