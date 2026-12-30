import PacificNativeKit

// Keep the real window in the stack. Only its painted representation changes.
// The regular release handler still owns placement and preference persistence.
private var movingTint:(id:String,original:Box)?
var tintedWindow:String? {movingTint?.id}

private func eligibleForTint(_ id:String)->Bool {
    on("tintedDrag") && !noteProcess && !monitorProcess && !panelProcess &&
        page==id && stack.last==id && !isSticky(id) && !isTiled(id) && !isFull(id) &&
        !showingOverview && !showingDesktop && !placingWidget && !captureCovers &&
        overlay.isEmpty && !layered && !asking && pending==nil && activeFileSheet==nil
}

func finishTintedMove(cancel:Bool=false) {
    guard let move=movingTint else {return}
    if cancel && stack.contains(move.id) {frames[move.id]=move.original}
    movingTint=nil
    preview_end()
}

func validateTintedMove() {
    guard let move=movingTint else {return}
    if drag?.id != move.id || !eligibleForTint(move.id) ||
        frames[move.id]?.w != move.original.w || frames[move.id]?.h != move.original.h {
        finishTintedMove()
    }
}

func moveTintedWindow(_ x:Int,_ y:Int)->Bool {
    guard let grip=drag,let old=frames[grip.id],pointerDown else {return false}
    guard x>=0 && y>=0 else {
        if movingTint != nil {finishTintedMove(cancel:true);drag=nil;pointerDown=false;return true}
        return false
    }
    if movingTint==nil && !eligibleForTint(grip.id) {return false}
    let rect=DesktopLayout.constrained(Box(x-grip.x,y-grip.y,old.w,old.h),to:desktopWork)
    if movingTint==nil {
        // Avoid a flash for a click or slight hand movement on the title bar.
        if max(abs(rect.x-old.x),abs(rect.y-old.y))<4 {return true}
        guard preview_start(Int32(rect.x),Int32(rect.y),Int32(rect.w),Int32(rect.h),
                            on("reduceTransparency") || on("contrast") ? 1:0,
                            prefs["accent"] == nil || prefs["accent"] == "blue" ? -1:Int32(tint)) != 0 else {return false}
        movingTint=(grip.id,old)
        dirty()
    } else if rect != old {
        preview_position(Int32(rect.x),Int32(rect.y))
    }
    pointerX=x;pointerY=y
    placed.insert(grip.id)
    frames[grip.id]=rect
    return true
}
