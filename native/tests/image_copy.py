"""Run with Desktop, the packaged native directory and an evidence folder."""
from pathlib import Path
import io,json,subprocess,sys,time
from PIL import Image
sys.path.insert(0,sys.argv[1])
from pacificpilot.native import NativeSandbox

native=Path(sys.argv[2]).resolve()
out=Path(sys.argv[3]).resolve()
out.mkdir(parents=True,exist_ok=True)
green,blue,pink=(37,166,124),(33,85,175),(202,65,148)
def near(a,b):return sum(abs(x-y) for x,y in zip(a,b))<14

def check(desk,scale):
    def key(keys):desk("key",keys=keys)
    def move(x,y):desk("move",x=x,y=y,seconds=.15)
    def click(x,y,button="left"):desk("click",x=x,y=y,button=button)
    def state():
        return json.loads((desk.run/"pacific-pilot/navigation").read_text())
    def wait(fn,why):
        stop=time.monotonic()+8
        while True:
            if result:=fn():return result
            assert time.monotonic()<stop,(why,state(),desk.logs(6))
            time.sleep(.12)
    def shot(name):
        path=out/f"{scale}x-{name}.png"
        desk("look",path=str(path),scale=1,cursor=False)
        with Image.open(path) as im:return im.convert("RGB")
    def picture(name,color=green):
        def ready():
            im=shot(name)
            if near(im.getpixel((600,360)),color):return im
        return wait(ready,name)
    def bounds(im):
        xs=[i for i in range(1200) if near(im.getpixel((i,360)),green)]
        ys=[i for i in range(800) if near(im.getpixel((600,i)),green)]
        return min(xs),min(ys),max(xs)+1,max(ys)+1
    def png(size,color):
        def read():
            proc=subprocess.run(["wl-paste","--no-newline","-t","image/png"],env=desk.env,capture_output=True,timeout=3)
            if proc.returncode:return
            with Image.open(io.BytesIO(proc.stdout)) as im:
                if im.format=="PNG" and im.size==size:
                    assert near(im.getpixel((30,30)),pink)
                    assert near(im.getpixel((30,size[1]-30)),color)
                    return True
        wait(read,"clipboard PNG")
        types=subprocess.check_output(["wl-paste","--list-types"],env=desk.env,text=True)
        assert "image/png" in types and "text/plain" not in types and "text/uri-list" not in types,types
    docs=desk.home/".local/share/pacific-native/Documents"
    docs.mkdir(exist_ok=True)
    portrait=(379*scale,487*scale)
    for name,dim,color in [("Alpine.jpg",(740,510),blue),("Cove.png",portrait,green)]:
        image=Image.new("RGB",dim,color)
        image.paste(pink,(15,15,65,65))
        image.save(docs/name)
    original=(docs/"Cove.png").read_bytes()
    time.sleep(1)
    key("super+shift+o")
    wait(lambda:state()["app"]=="files","Documents")
    key("super+r")
    time.sleep(.8)
    click(481,201)
    key("space")
    picture("panel")
    time.sleep(.65)
    quick=shot("panel")
    assert state()["overlay"]=="quick"
    print("Quick Look",bounds(quick),flush=True)
    assert all(abs(a-b)<=1 for a,b in zip(bounds(quick),(344,72,855,728)))
    click(600,380,"right")
    wait(lambda:state()["overlay"]=="titleActions","panel menu")
    menu=shot("panel-menu")
    for x in (344,854):
        assert near(quick.getpixel((x,360)),menu.getpixel((x,360))),"The menu changed the image edge"
    click(651,397)
    png(portrait,green)
    assert state()["overlay"]=="quick"
    key("Left")
    picture("landscape",blue)
    key("super+c")
    png((740,510),blue)
    key("Right")
    picture("return")
    key("Escape")
    key("super+o")
    wait(lambda:state()["app"]=="preview","photo window")
    move(600,370)
    picture("viewer")
    time.sleep(.5)
    im=shot("viewer")
    x,y,r,b=bounds(im)
    print("Viewer",x,y,r,b,flush=True)
    assert abs((r-x)-(b-y)*379/487)<=2
    if scale==1:assert (r-x,b-y)==(379,487)
    if y>34:assert not near(im.getpixel((600,y-4)),(30,30,32) if scale==1 else (255,255,255))
    move(r-78,y+15)
    hover=shot("hover")
    for point in [(x+2,360),(r-3,360),(600,b-3)]:
        assert near(hover.getpixel(point),green),(point,hover.getpixel(point))
    click(r-78,y+15)
    move(600,370)
    time.sleep(.5)
    framed=shot("framed")
    left,top,right,bottom=bounds(framed)
    print("Framed",left,top,right,bottom,flush=True)
    assert abs((right-left)-(bottom-top)*379/487)<=2 and top>y+8
    if scale==1:assert (right-left,bottom-top)==(379,487)
    click(right+5-78,top-16)
    move(600,370)
    time.sleep(.4)
    assert bounds(shot("restored"))==(x,y,r,b)
    click(600,380,"right")
    wait(lambda:state()["overlay"]=="previewMenu","photo menu")
    shot("menu")
    click(651,397)
    png(portrait,green)
    if scale==1:
        subprocess.run(["wl-copy","--type","text/plain"],input=b"test",env=desk.env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=4,check=True)
        wait(lambda:subprocess.run(["wl-paste","--no-newline","-t","text/plain"],env=desk.env,capture_output=True,timeout=3).stdout==b"test","replace clipboard")
        key("super+equal")
        key("super+c")
        png(portrait,green)
    key("super+w")
    wait(lambda:state()["app"]!="preview","close viewer")
    click(700,395)
    wait(lambda:state()["app"]=="files","return to Finder")
    key("super+v")
    pasted=wait(lambda:next(docs.glob("Pasted*.png"),None),"Finder paste")
    with Image.open(pasted) as result:
        assert result.size==portrait and near(result.getpixel((30,30)),pink)
    assert (docs/"Cove.png").read_bytes()==original
    logs=desk.logs()
    assert "Traceback" not in logs and "Pacific-Native is running." in logs,logs
    print(f"{scale}× menus, portrait, landscape, toggle, clipboard, Finder paste and unchanged source passed.",flush=True)

for scale in [int(n) for n in sys.argv[4:]] or (1,2):
    settings={"titleBarTheme":"GrayAcrylic","reduceMotion":1,"frame.borderless":1,"do_not_disturb":1}
    with NativeSandbox(native,1200*scale,800*scale,dark=scale==1,scale=scale,settings=settings) as desk:
        check(desk,scale)
