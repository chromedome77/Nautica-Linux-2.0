/// Where the choices of a segmented control lie. Every one in the system gets its spacing from here.
public enum Segments {
    /// Between the tray and the chosen segment, on all four sides, and the corner radii that follow from it.
    public static let pad=3,gap=2,height=28,radius=8,inner=5
    /// The tray's width when every label has the same comfortable air on both sides.
    public static func width(_ labels:[Int],air:Int=12)->Int {
        labels.reduce(0,+)+labels.count*air*2+pad*2+gap*max(0,labels.count-1)
    }
    /// One cell for each label. What is left over is shared equally, so the air around every label is the same.
    public static func cells(_ tray:Box,_ labels:[Int])->[Box] {
        let n=labels.count
        guard n>0 else {return []}
        let room=tray.w-pad*2-gap*(n-1),spare=room-labels.reduce(0,+)
        // When the labels don't fit, equal cells are fairer than cutting only the long ones.
        var x=tray.x+pad
        return labels.indices.map{i in
            let w=spare<n*6 ? room*(i+1)/n-room*i/n:labels[i]+spare*(i+1)/n-spare*i/n
            defer {x+=w+gap}
            return Box(x,tray.y+pad,w,tray.h-pad*2)
        }
    }
}
