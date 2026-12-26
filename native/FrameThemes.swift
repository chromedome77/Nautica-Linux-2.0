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
for theme in TitleBarTheme.variants {
    let frame=Box(0,0,800,DiminutiveTitleBar.height)
    let hit=DiminutiveTitleBar(frame,threeControls:true).close
    for controls in WindowControls.allCases {
        for dark in [false,true] {
            let m=theme.material(dark:dark)
            for contrast in [false,true] {
                let name=theme.frame(dark:dark,contrast:contrast,controls:controls)
                print(name,dark ? 1:0,frame.h,12,hit.w,hit.x,hit.y,m.fallback,m.text,m.tools,
                      contrast ? m.tools:m.fallback,contrast ? m.tools:m.fallback,
                      DiminutiveTitleBar.rim,m.fill,m.symbol,controls == .color ? 1:0,contrast ? 1:0,Int((theme.controlScale*100).rounded()))
            }
        }
    }
}
