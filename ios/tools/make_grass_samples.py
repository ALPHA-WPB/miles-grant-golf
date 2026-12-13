# Grass samples shown to the owner 2026-12-13 (he picked option C: ~80 px blades on a 410x502 Ultra screen, a few small
# water drops). Original procedural texture, no photos. Output dir below is the cloud project folder; change it on the Mac.
# For the app, reuse grass() at a larger size and make it seamless (wrap blades across edges).
import numpy as np, math, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
W,H=410,502  # Apple Watch Ultra 49mm screen px
S=2          # supersample
rng=np.random.default_rng(7)

def blade(d, x, y, ang, length, width, base_c, tip_c, curve, hi_side):
    n=12; pts=[(x,y)]; a=ang
    for i in range(n):
        a+=curve/n
        pts.append((pts[-1][0]+math.cos(a)*length/n, pts[-1][1]+math.sin(a)*length/n))
    for i in range(n):
        t=i/n; t2=(i+1)/n
        w1=width*(1-t)**0.6*0.5+0.4; w2=width*(1-t2)**0.6*0.5+0.4
        (x1,y1),(x2,y2)=pts[i],pts[i+1]
        dx,dy=x2-x1,y2-y1; l=math.hypot(dx,dy) or 1; nx,ny=-dy/l,dx/l
        c=tuple(int(base_c[k]+(tip_c[k]-base_c[k])*t) for k in range(3))
        d.polygon([(x1+nx*w1,y1+ny*w1),(x2+nx*w2,y2+ny*w2),(x2-nx*w2,y2-ny*w2),(x1-nx*w1,y1-ny*w1)],fill=c)
        # thin specular edge on the lit side, and a darker midrib groove
        hc=tuple(min(255,int(v*1.45+22)) for v in c)
        sx=hi_side*w1*0.55; sx2=hi_side*w2*0.55
        d.line([(x1+nx*sx,y1+ny*sx),(x2+nx*sx2,y2+ny*sx2)],fill=hc,width=max(1,int(width*0.13)))
        gc=tuple(int(v*0.78) for v in c)
        d.line([(x1,y1),(x2,y2)],fill=gc,width=max(1,int(width*0.07)))

def grass(blade_px, direction=None, seed=1, droplets=0, dead=0.035):
    r=np.random.default_rng(seed)
    w,h=W*S,H*S
    img=Image.new('RGB',(w,h),(8,26,8))
    L=blade_px*S; Wd=L*0.12
    layers=7
    per=int(w*h/(L*Wd)*0.9)
    for layer in range(layers):
        d=ImageDraw.Draw(img)
        depth=layer/(layers-1)          # 0 deep .. 1 top
        light=0.38+0.62*depth
        for _ in range(per):
            x=r.uniform(-L,w+L); y=r.uniform(-L,h+L)
            ang=r.uniform(0,2*math.pi) if direction is None else direction+r.normal(0,0.5)
            ln=L*r.uniform(0.6,1.2); wd=Wd*r.uniform(0.75,1.3)
            if r.random()<dead:
                base=np.array([95,88,45]); tip=np.array([190,170,95])
            else:
                v=r.uniform(0,1)
                base=np.array([18+14*v,62+30*v,14+8*v]); tip=np.array([70+45*v,150+55*v,38+20*v])
            k=light*r.uniform(0.88,1.1)
            blade(d,x,y,ang,ln,wd,tuple(int(c) for c in base*k),tuple(int(min(255,c*k)) for c in tip),r.normal(0,0.6),1 if r.random()<0.5 else -1)
        if layer<layers-1:
            # ambient occlusion: everything below the next layer sits slightly in shadow
            img=Image.eval(img,lambda v:int(v*0.9))
    if droplets:
        ov=Image.new('RGBA',img.size,(0,0,0,0)); od=ImageDraw.Draw(ov)
        for _ in range(droplets):
            x=r.uniform(20,w-20); y=r.uniform(20,h-20); rad=r.uniform(0.07,0.13)*L*0.5+3*S
            od.ellipse((x-rad,y-rad*0.85,x+rad,y+rad*0.85),fill=(170,215,160,55),outline=(5,25,5,110),width=max(1,int(rad*0.16)))
            od.ellipse((x-rad*0.3,y+rad*0.25,x+rad*0.55,y+rad*0.6),fill=(220,255,210,60))
            hr=rad*0.26
            od.ellipse((x-rad*0.42-hr,y-rad*0.38-hr,x-rad*0.42+hr,y-rad*0.38+hr),fill=(255,255,255,235))
        img=Image.alpha_composite(img.convert('RGBA'),ov).convert('RGB')
    return img.resize((W,H),Image.LANCZOS)

def font(sz, bold=True):
    for p in ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]:
        return ImageFont.truetype(p, sz)

def glass(base, box, radius, text_lines):
    x0,y0,x1,y1=box
    region=base.crop(box).filter(ImageFilter.GaussianBlur(8))
    dark=Image.blend(region, Image.new('RGB',region.size,(0,0,0)), 0.9)
    mask=Image.new('L',region.size,0); ImageDraw.Draw(mask).rounded_rectangle((0,0,region.size[0]-1,region.size[1]-1),radius,fill=255)
    base.paste(dark,(x0,y0),mask)
    d=ImageDraw.Draw(base,'RGBA')
    d.rounded_rectangle(box,radius,outline=(255,255,255,52),width=2)
    for (txt,sz,col,dy) in text_lines:
        f=font(sz); tw=d.textlength(txt,font=f)
        d.text(((x0+x1)/2-tw/2, y0+dy), txt, font=f, fill=col)

def mock(g):
    m=g.copy()
    gold=(212,175,55); white=(255,255,255)
    glass(m,(18,22,230,70),24,[("Hole 1 · Par 5",26,gold,8)])
    d=ImageDraw.Draw(m); f=font(26); d.text((330,30),"2:10",font=f,fill=white)
    glass(m,(18,90,200,250),28,[("158",88,white,18),("YARDS TO PIN",18,gold,120)])
    # ball button
    bx=(212,90,392,250)
    d=ImageDraw.Draw(m,'RGBA')
    d.rounded_rectangle(bx,28,fill=(245,245,240,255),outline=gold,width=5)
    for i in range(40):  # dimples
        cx=bx[0]+20+(i%8)*20+(10 if (i//8)%2 else 0); cy=bx[1]+18+(i//8)*28
        if cx<bx[2]-12: d.ellipse((cx-5,cy-5,cx+5,cy+5),fill=(215,215,208,255))
    f=font(30); 
    for j,t in enumerate(["TAP","BEFORE","SWING"]):
        tw=d.textlength(t,font=f); d.text(((bx[0]+bx[2])/2-tw/2,bx[1]+28+j*38),t,font=f,fill=(20,60,20))
    glass(m,(18,266,392,322),28,[("Wind 9 mph  ·  Front 146",24,white,13)])
    glass(m,(18,338,198,470),28,[("▤",40,gold,14),("Scorecard",26,white,74)])
    glass(m,(212,338,392,470),28,[("Map",26,white,74)])
    d=ImageDraw.Draw(m); cx,cy=302,375
    d.polygon([(cx-22,cy-14),(cx-8,cy-20),(cx+8,cy-14),(cx+22,cy-20),(cx+22,cy+16),(cx+8,cy+22),(cx-8,cy+16),(cx-22,cy+22)],fill=gold)
    d.line([(cx-8,cy-20),(cx-8,cy+16)],fill=(0,0,0),width=2); d.line([(cx+8,cy-14),(cx+8,cy+22)],fill=(0,0,0),width=2)
    # round screen corners
    mask=Image.new('L',(W,H),0); ImageDraw.Draw(mask).rounded_rectangle((0,0,W-1,H-1),70,fill=255)
    out=Image.new('RGB',(W,H),(0,0,0)); out.paste(m,(0,0),mask)
    return out

def frame(screen,label):
    pad=46; fw,fh=W+pad*2,H+pad*2
    canvas=Image.new('RGB',(fw+40,fh+110),(236,236,232))
    d=ImageDraw.Draw(canvas)
    d.rounded_rectangle((20,20,20+fw,20+fh),110,fill=(150,148,140))
    d.rounded_rectangle((28,28,12+fw,12+fh),102,fill=(10,10,10))
    canvas.paste(screen,(20+pad,20+pad))
    f=font(30); tw=d.textlength(label,font=f); d.text(((fw+40)/2-tw/2,fh+50),label,font=f,fill=(30,30,30))
    return canvas

opts=[("A  Close-up",30,None,11,6),("B  Closer, mown one way",50,-1.3,23,5),("C  Closest",80,None,37,7)]
frames=[]
import os
out="/mnt/project-files/watch/grass-samples/"; os.makedirs(out,exist_ok=True)
for i,(lab,z,dirn,seed,dr) in enumerate(opts):
    g=grass(z,dirn,seed,dr)
    g.save(f"/tmp/grass/tex_{'ABC'[i]}.png")
    m=mock(g); m.save(f"{out}option-{'ABC'[i]}-watch-49mm.png")
    g.save(f"{out}option-{'ABC'[i]}-grass-only.png")
    frames.append(frame(m,lab))
tot=Image.new('RGB',(sum(f.width for f in frames)+40,frames[0].height+20),(236,236,232))
x=10
for f in frames: tot.paste(f,(x,10)); x+=f.width+10
tot.save(f"{out}grass-options.png")
print("ok")
