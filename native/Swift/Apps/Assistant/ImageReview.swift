import PacificNativeKit
import Glibc

func imageSummary(_ count:Int)->String {count==1 ? "1 image":"\(count) images"}
var imageDestination:String {
    on("aiPrivate") ? "Private · text only":answererID=="codex" ? "Codex · image included":"Text only · choose Codex for images"
}

func reviewPictures(_ b:Box,_ ref:String,_ count:Int,_ selected:Int) {
    let multi=count>1,frame=b.child(0,0,b.w,b.h-(multi ? 62:0))
    func path(_ i:Int)->String {"/run/insights/\(ref)-\(i).jpg"}
    let image=path(selected)
    gpu.rect(frame,ink,10,0.045)
    if access(image,R_OK) != 0 {
        gpu.text("Preview expired. Attach the image again.",frame.cx,frame.cy,12,muted,center:true)
    } else if page != "aibrief" || !gpu.photo(image,filling:frame.inset(8),corner:5) {
        if let (w,h)=gpu.photoSize(image),w>0 {gpu.photo(image,CameraLayout.fit(frame.inset(8),w,h),5,1)}
    }
    guard multi else {return}
    let pitch=min(62,b.w/count)
    for i in 0..<count {
        let box=Box(b.cx-count*pitch/2+i*pitch,b.bottom-52,pitch-6,52)
        if i==selected {gpu.outline(box,7,tint);gpu.outline(box.inset(1),6,tint)}
        if let (w,h)=gpu.photoSize(path(i)),w>0 {gpu.photo(path(i),CameraLayout.fit(box.inset(4),w,h),4,1)}
        button(box){selectReviewImage(i)}
    }
}
