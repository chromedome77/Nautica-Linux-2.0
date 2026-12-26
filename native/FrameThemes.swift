import PacificNativeKit

// One row per theme, consumed by window_lights.py at build time.
let bar=Box(0,0,800,Metric.titleHeight)
let light=DesktopLayout.titleLight(bar,0)
let target=DesktopLayout.lightTarget(light)
precondition(target.w>=20 && target.right==DesktopLayout.lightTarget(DesktopLayout.titleLight(bar,1)).x)
precondition(target.y>=0 && target.bottom<=bar.h)
for dark in [true,false] {
    let palette=Palette(dark:dark)
    for contrast in [false,true] {
        let secondary=palette.secondaryText(contrast:contrast)
        let edge=contrast ? secondary:palette.keyline
        let idleEdge=contrast ? secondary:palette.line
        print(palette.frameTheme(contrast:contrast), dark ? 1:0, bar.h, light.w, target.w, target.x, light.y,
              palette.bar.rgb, palette.text.rgb, secondary.rgb, edge.rgb, idleEdge.rgb)
    }
}
