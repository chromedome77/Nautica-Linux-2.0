"""Check the captured Native Details sheet at 1280×720 and 1024×600."""
from pathlib import Path
import sys
from PIL import Image


def span(image, point, delta):
    x,y = point
    dx,dy = delta
    colour = image.getpixel(point)
    low = high = 0
    while image.getpixel((x+dx*(low-1),y+dy*(low-1))) == colour:
        low -= 1
    while image.getpixel((x+dx*(high+1),y+dy*(high+1))) == colour:
        high += 1
    return low, high


def check(image, top):
    left = (image.width-692)//2
    # Side fill is flush on the left. The content stops just inside
    # the outline, and the footer is separated by a one-pixel rule.
    y = top+293
    x = left+221
    assert span(image,(left+111,y),(1,0)) == (-111,96)
    assert span(image,(x,top+360),(1,0)) == (-12,469)
    assert span(image,(x,y),(0,1)) == (1-293,375-293)
    assert span(image,(x,top+409),(0,1)) == (377-409,437-409)
    for i in range(4):
        point = (left+450,top+20+i*38+19)
        assert span(image,point,(0,1)) == (-18,17 if i==3 else 18)
    print(image.size, "Details 692 × 439, sidebar 208, TCP/IP rows 38")


for capture,top in (("TCP",88),("TCP-Dark",28)):
    with Image.open(Path(sys.argv[1])/f"V032-{capture}.png") as image:
        check(image,top)
