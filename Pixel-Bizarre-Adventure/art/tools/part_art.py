# Original pixel art for the Part carousel, campaign maps and landmarks.
import math, random
from PIL import Image, ImageDraw
import os, sys
OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'parts') + os.sep
BAYER=[[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]
def lerp(a,b,t): return tuple(int(a[i]+(b[i]-a[i])*t) for i in range(3))
def grad(img,box,stops,steps=6):
    x0,y0,x1,y1=box; px=img.load()
    for y in range(y0,y1):
        t=(y-y0)/max(1,(y1-y0-1))
        for x in range(x0,x1):
            tt=min(1,max(0,t+(BAYER[y%4][x%4]/16-0.5)/steps))
            k=tt*(len(stops)-1); i=min(int(k),len(stops)-2); f=k-i
            f=round(f*steps)/steps
            px[x,y]=lerp(stops[i],stops[i+1],f)
def ridge(d,w,base,amp,freq,color,seed,top=0):
    r=random.Random(seed); ph=[r.random()*6 for _ in range(3)]
    for x in range(w):
        y=base-amp*(0.6*math.sin(x*freq+ph[0])+0.3*math.sin(x*freq*2.3+ph[1])+0.15*math.sin(x*freq*5.1+ph[2]))
        d.line([(x,int(y)),(x,999)],fill=color)
def stars(d,w,h,n,seed,col=(255,244,214)):
    r=random.Random(seed)
    for _ in range(n): d.point((r.randrange(w),r.randrange(h)),fill=col)
def outline_rect(d,box,fill,ink=(24,16,32)):
    d.rectangle(box,fill=ink); x0,y0,x1,y1=box; d.rectangle((x0+1,y0+1,x1-1,y1-1),fill=fill)
def save(img,name,scale=4):
    img.resize((img.width*scale,img.height*scale),Image.NEAREST).save(OUT+name)

W,H=128,72
INK=(24,16,32)
# ---------- Thumbnails ----------
def t1():
    im=Image.new('RGB',(W,H)); grad(im,(0,0,W,H),[(22,12,44),(70,28,78),(160,60,80)]); d=ImageDraw.Draw(im)
    stars(d,W,30,40,1)
    d.ellipse((92,6,110,24),fill=(250,236,196)); d.ellipse((97,6,113,22),fill=(70,28,70)) # crescent-ish
    ridge(d,W,56,6,0.05,(40,22,52),2)
    # castle on hill
    c=(28,14,36)
    d.polygon([(30,60),(64,34),(98,60)],fill=c)
    for x,h,w in [(44,22,8),(56,30,10),(70,26,8),(82,18,6)]:
        d.rectangle((x,40-h+12,x+w,52),fill=c)
        d.polygon([(x-1,40-h+12),(x+w//2,40-h+4),(x+w+1,40-h+12)],fill=c)
    for x,y in [(59,26),(60,34),(72,32),(47,36)]: d.point((x,y),fill=(250,210,90))
    d.rectangle((0,62,W,H),fill=(18,10,24))
    for x in range(0,W,6): d.line([(x,62),(x+3,58)],fill=(30,18,40))
    # red cape figure silhouette
    d.rectangle((14,50,17,62),fill=(150,30,50)); d.rectangle((15,47,16,49),fill=(230,190,150))
    return im
def t2():
    im=Image.new('RGB',(W,H)); grad(im,(0,0,W,H),[(250,214,150),(240,150,90),(120,90,140)]); d=ImageDraw.Draw(im)
    d.ellipse((50,30,78,58),fill=(255,236,170))
    ridge(d,W,44,10,0.04,(140,110,150),3); ridge(d,W,52,6,0.07,(96,78,110),4)
    # snow caps
    # stone pillars (henge)
    s=(70,58,74); hi=(120,104,112)
    for x in [16,30,92,106]:
        d.rectangle((x,40,x+8,64),fill=s); d.line([(x+1,41),(x+1,63)],fill=hi)
    d.rectangle((14,36,40,41),fill=s); d.rectangle((90,36,116,41),fill=s)
    d.rectangle((0,63,W,H),fill=(58,72,50))
    for x in range(0,W,3): d.point((x,63-(x%2)),fill=(90,110,70))
    return im
def t3():
    im=Image.new('RGB',(W,H)); grad(im,(0,0,W,H),[(70,120,200),(250,170,100),(250,210,140)]); d=ImageDraw.Draw(im)
    d.ellipse((96,18,116,38),fill=(255,240,190))
    sand=(214,164,90); dark=(170,120,64)
    d.polygon([(8,58),(40,22),(72,58)],fill=sand); d.polygon([(40,22),(72,58),(48,58)],fill=dark)
    d.polygon([(60,58),(84,32),(108,58)],fill=sand); d.polygon([(84,32),(108,58),(90,58)],fill=dark)
    for y in range(28,58,5):
        d.line([(40-(y-22),y),(40+(y-22)-14,y)],fill=(196,146,78))
    d.rectangle((0,56,W,H),fill=(230,186,110))
    for x in range(0,W,7): d.line([(x,62+(x%3)),(x+4,62+(x%3))],fill=(206,156,90))
    # palm
    d.line([(116,70),(118,48)],fill=(90,60,40),width=2)
    for dx,dy in [(-8,3),(8,3),(-6,-2),(6,-2),(0,-4)]: d.line([(118,48),(118+dx,48+dy)],fill=(50,110,60),width=2)
    return im
def t4():
    im=Image.new('RGB',(W,H)); grad(im,(0,0,W,H),[(110,170,240),(170,210,250),(240,240,250)]); d=ImageDraw.Draw(im)
    for cx,cy in [(20,12),(80,8),(108,18)]:
        d.ellipse((cx,cy,cx+18,cy+7),fill=(255,255,255)); d.ellipse((cx+6,cy-3,cx+16,cy+5),fill=(255,255,255))
    d.rectangle((0,44,W,56),fill=(60,130,190))
    for x in range(0,W,5): d.point((x,47+(x%3)),fill=(140,200,240))
    # houses
    r=random.Random(5)
    x=2
    while x<W:
        w=r.choice([12,14,16]); h=r.choice([10,12,14]); col=r.choice([(220,200,170),(200,210,220),(230,180,160),(190,200,170)])
        roof=r.choice([(160,60,60),(70,90,130),(90,70,60)])
        y=60-h
        d.rectangle((x,y,x+w,60),fill=col); d.polygon([(x-1,y),(x+w//2,y-6),(x+w+1,y)],fill=roof)
        d.rectangle((x+3,y+3,x+5,y+5),fill=(90,140,190)); d.rectangle((x+w-6,y+3,x+w-4,y+5),fill=(90,140,190))
        x+=w+3
    d.rectangle((0,60,W,H),fill=(110,110,120))
    for x in range(0,W,10): d.line([(x,66),(x+5,66)],fill=(240,230,120))
    return im
def t5():
    im=Image.new('RGB',(W,H)); grad(im,(0,0,W,H),[(240,180,110),(250,220,160),(200,160,170)]); d=ImageDraw.Draw(im)
    st=(200,160,110); sh=(150,112,80); win=(90,60,50)
    # colosseum ellipse wall
    d.rectangle((20,24,108,62),fill=st)
    d.polygon([(96,24),(108,30),(108,62),(96,62)],fill=sh)
    for row,y in enumerate([28,40,52]):
        for x in range(24,104,8):
            d.rectangle((x,y,x+4,y+7),fill=win); d.point((x+2,y-1),fill=win)
    # broken top
    for x in range(20,108):
        if (x//5)%3==0: d.point((x,23),fill=st)
    d.polygon([(70,24),(108,24),(108,14),(100,18),(92,16),(84,20),(76,18)],fill=(240,180,110))
    d.rectangle((0,62,W,H),fill=(170,140,100))
    # gold ladybug brooch accent
    d.ellipse((6,64,12,70),fill=(240,200,60)); d.point((9,65),fill=INK)
    return im
for i,f in enumerate([t1,t2,t3,t4,t5],1): save(f(),f'thumb{i}.png')

# ---------- Maps (old-timey parchment, water in colour) ----------
MW,MH=266,98
def parchment(seed,land=(196,162,112)):
    im=Image.new('RGB',(MW,MH),land); px=im.load(); r=random.Random(seed)
    for y in range(MH):
        for x in range(MW):
            n=math.sin(x*0.05+seed)*math.cos(y*0.08+seed*2)+0.5*math.sin((x+y)*0.11)
            v=n+ (BAYER[y%4][x%4]/16-0.5)*0.8
            if v>0.9: px[x,y]=lerp(land,(150,116,72),0.45)
            elif v<-0.9: px[x,y]=lerp(land,(226,200,150),0.5)
    return im
def water(im,poly,col):
    d=ImageDraw.Draw(im); d.polygon(poly,fill=col)
    edge=lerp(col,(30,30,50),0.4); d.line(poly+[poly[0]],fill=edge)
    for i in range(0,len(poly)): pass
    r=random.Random(len(poly))
    xs=[p[0] for p in poly]; ys=[p[1] for p in poly]
    for _ in range(40):
        x=r.randrange(min(xs),max(xs)); y=r.randrange(min(ys),max(ys))
        if im.getpixel((x,y))==col: d.line([(x,y),(x+3,y)],fill=lerp(col,(255,255,255),0.35))
def river(im,pts,col,w=3):
    d=ImageDraw.Draw(im); d.line(pts,fill=lerp(col,(30,30,50),0.4),width=w+2); d.line(pts,fill=col,width=w)
def trees(im,n,seed,area,col=(96,96,52)):
    d=ImageDraw.Draw(im); r=random.Random(seed); x0,y0,x1,y1=area
    for _ in range(n):
        x=r.randrange(x0,x1); y=r.randrange(y0,y1)
        d.polygon([(x,y-4),(x-3,y+1),(x+3,y+1)],fill=col); d.point((x,y+2),fill=(80,56,36))
def hills(im,n,seed,area,col=(150,112,70)):
    d=ImageDraw.Draw(im); r=random.Random(seed); x0,y0,x1,y1=area
    for _ in range(n):
        x=r.randrange(x0,x1); y=r.randrange(y0,y1)
        d.arc((x-6,y-4,x+6,y+4),180,360,fill=col); d.arc((x-3,y-2,x+3,y+2),180,360,fill=lerp(col,(255,240,200),0.3))
def frame(im):
    d=ImageDraw.Draw(im); d.rectangle((0,0,MW-1,MH-1),outline=(110,80,50)); d.rectangle((1,1,MW-2,MH-2),outline=(150,116,72))
    # compass
    cx,cy=MW-14,MH-14; c=(110,80,50)
    d.line([(cx,cy-7),(cx,cy+7)],fill=c); d.line([(cx-7,cy),(cx+7,cy)],fill=c); d.point((cx,cy-8),fill=(170,40,40))
def m1():  # Victorian England: grey-green land, river Thames style, sea west
    im=parchment(1); water(im,[(0,0),(26,0),(34,20),(22,46),(30,70),(16,98),(0,98)],(70,110,150))
    river(im,[(26,40),(70,48),(120,40),(170,58),(220,52),(266,64)],(90,130,170)); trees(im,40,1,(40,10,260,90),(80,96,56)); hills(im,12,2,(60,5,250,40)); frame(im); return im
def m2():  # Alps / Rome: mountains and lake
    im=parchment(2,(200,170,120)); water(im,[(120,60),(160,56),(176,72),(150,86),(118,80)],(80,150,170))
    d=ImageDraw.Draw(im); r=random.Random(3)
    for _ in range(22):
        x=r.randrange(10,256); y=r.randrange(12,50)
        d.polygon([(x,y-8),(x-7,y+3),(x+7,y+3)],fill=(140,110,80)); d.polygon([(x,y-8),(x-2,y-5),(x+2,y-5)],fill=(240,236,226))
    trees(im,20,4,(20,55,250,95)); frame(im); return im
def m3():  # Egypt: desert with Nile
    im=parchment(3,(222,186,120)); river(im,[(40,98),(60,70),(52,40),(80,20),(96,0)],(60,140,170),4)
    d=ImageDraw.Draw(im)
    for x,y in [(58,74),(70,30),(48,46)]:
        d.rectangle((x-6,y-1,x+8,y+2),fill=(110,150,70))
    water(im,[(160,0),(266,0),(266,18),(220,14),(180,10)],(70,120,170))
    for x in range(100,256,14):
        for y in range(30,90,16): d.arc((x,y,x+10,y+5),180,360,fill=(196,150,90))
    frame(im); return im
def m4():  # Morioh: coastal town, sea south
    im=parchment(4,(200,180,130)); water(im,[(0,74),(60,80),(120,72),(190,82),(266,76),(266,98),(0,98)],(60,130,190))
    river(im,[(130,0),(140,30),(126,60),(130,76)],(90,150,200))
    d=ImageDraw.Draw(im); r=random.Random(9)
    for _ in range(40):
        x=r.randrange(20,250); y=r.randrange(10,66)
        d.rectangle((x,y,x+3,y+2),fill=(150,96,70)); d.point((x+1,y-1),fill=(120,70,60))
    trees(im,15,5,(10,5,250,40)); frame(im); return im
def m5():  # Italy: Naples bay, roads, ruins
    im=parchment(5,(206,170,116)); water(im,[(0,40),(30,46),(50,70),(40,98),(0,98)],(50,120,180))
    water(im,[(200,98),(220,80),(266,74),(266,98)],(50,120,180))
    d=ImageDraw.Draw(im)
    for pts in [[(50,60),(120,50),(200,58),(250,30)],[(120,50),(130,10)]]: d.line(pts,fill=(170,130,86),width=2)
    hills(im,14,6,(80,8,250,90),(140,104,66)); trees(im,24,7,(60,10,250,90),(100,110,60)); frame(im); return im
for i,f in enumerate([m1,m2,m3,m4,m5],1): save(f(),f'map{i}.png',2)

# ---------- Landmarks (24x24, transparent) ----------
def L(): return Image.new('RGBA',(24,24),(0,0,0,0))
def lm_tower(main,roof):
    im=L(); d=ImageDraw.Draw(im); d.rectangle((7,8,16,22),fill=INK); d.rectangle((8,9,15,21),fill=main)
    d.polygon([(6,9),(11,2),(12,2),(17,9)],fill=INK); d.polygon([(8,8),(11,3),(12,3),(15,8)],fill=roof)
    d.rectangle((10,16,13,21),fill=INK); d.point((11,12),fill=(250,210,90)); return im
def lm_castle(main,roof):
    im=L(); d=ImageDraw.Draw(im); d.rectangle((2,10,21,22),fill=INK); d.rectangle((3,11,20,21),fill=main)
    for x in (2,16): d.rectangle((x,4,x+5,12),fill=INK); d.rectangle((x+1,5,x+4,12),fill=main); d.polygon([(x,5),(x+2,0),(x+3,0),(x+5,5)],fill=roof)
    for x in range(8,16,3): d.rectangle((x,8,x+1,10),fill=INK)
    d.rectangle((9,15,14,21),fill=INK); d.point((5,8),fill=(250,210,90)); d.point((18,8),fill=(250,210,90)); return im
def lm_pyramid():
    im=L(); d=ImageDraw.Draw(im); d.polygon([(0,22),(12,3),(23,22)],fill=INK); d.polygon([(2,21),(12,5),(21,21)],fill=(222,176,96))
    d.polygon([(12,5),(21,21),(14,21)],fill=(176,128,70)); d.rectangle((10,17,12,21),fill=INK); return im
def lm_pillars():
    im=L(); d=ImageDraw.Draw(im)
    for x in (3,15): d.rectangle((x,8,x+5,22),fill=INK); d.rectangle((x+1,9,x+4,21),fill=(140,126,134))
    d.rectangle((1,4,22,9),fill=INK); d.rectangle((2,5,21,8),fill=(170,156,160)); return im
def lm_house(main,roof):
    im=L(); d=ImageDraw.Draw(im); d.rectangle((4,11,19,22),fill=INK); d.rectangle((5,12,18,21),fill=main)
    d.polygon([(2,12),(11,3),(12,3),(21,12)],fill=INK); d.polygon([(4,11),(11,5),(12,5),(19,11)],fill=roof)
    d.rectangle((7,14,9,16),fill=(90,140,190)); d.rectangle((14,14,16,16),fill=(90,140,190)); d.rectangle((10,17,13,21),fill=INK); return im
def lm_colosseum():
    im=L(); d=ImageDraw.Draw(im); d.rectangle((1,6,22,22),fill=INK); d.rectangle((2,7,21,21),fill=(204,164,112))
    for y in (9,15):
        for x in range(4,20,4): d.rectangle((x,y,x+1,y+3),fill=(90,60,50))
    d.polygon([(14,6),(22,6),(22,2)],fill=INK); return im
GOLD=(250,210,90); STONE=(150,144,150); STONED=(110,104,116)
def lm_bigben():
    im=L(); d=ImageDraw.Draw(im)
    d.rectangle((8,7,15,23),fill=INK); d.rectangle((9,8,14,22),fill=(196,164,104))
    for y in range(13,22,3): d.line((9,y,14,y),fill=(160,126,74))
    d.rectangle((7,6,16,13),fill=INK); d.rectangle((8,7,15,12),fill=(206,176,112))
    d.ellipse((9,7,14,12),fill=INK); d.ellipse((10,8,13,11),fill=(248,240,210)); d.point((11,9),fill=INK); d.point((12,10),fill=INK)
    d.polygon([(8,6),(11,0),(12,0),(15,6)],fill=INK); d.polygon([(9,5),(11,1),(12,1),(14,5)],fill=(70,90,80))
    d.rectangle((10,19,13,22),fill=INK); return im
def lm_burning():
    im=lm_house((150,110,100),(90,50,50)); d=ImageDraw.Draw(im)
    for x,h in ((4,7),(9,10),(14,8),(18,6)):
        d.polygon([(x-2,12),(x,12-h),(x+2,12)],fill=(240,90,40)); d.polygon([(x-1,12),(x,12-h+3),(x+1,12)],fill=(255,210,80))
    d.rectangle((7,14,9,16),fill=(255,170,60)); d.rectangle((14,14,16,16),fill=(255,170,60)); return im
def lm_stonetower():
    im=L(); d=ImageDraw.Draw(im)
    d.rectangle((5,5,18,23),fill=INK); d.rectangle((6,6,17,22),fill=STONE)
    for x in range(5,19,3): d.rectangle((x,2,x+1,5),fill=INK); d.rectangle((x,3,x+1,5),fill=STONE) if x<18 else None
    d.rectangle((5,2,18,2),fill=(0,0,0,0))
    for y in range(9,22,4):
        for x in range(6+(y//4)%2*2,17,4): d.point((x,y),fill=STONED)
    d.rectangle((10,8,13,11),fill=INK); d.point((11,9),fill=GOLD)
    d.rectangle((9,17,14,22),fill=INK); return im
def lm_cactus():
    im=L(); d=ImageDraw.Draw(im); G=(70,150,80); GD=(40,100,60)
    for box in ((9,3,14,22),(3,8,7,15),(16,6,20,13)):
        x0,y0,x1,y1=box; d.rounded_rectangle((x0-1,y0-1,x1+1,y1+1),2,fill=INK); d.rounded_rectangle(box,2,fill=G)
    d.rectangle((5,14,9,16),fill=INK); d.rectangle((5,14,9,15),fill=G); d.rectangle((14,11,18,13),fill=INK); d.rectangle((14,11,18,12),fill=G)
    d.line((11,5,11,21),fill=GD); d.point((12,3),fill=(240,110,150)); d.rectangle((2,22,21,23),fill=(210,170,100)); return im
def lm_pillar():
    im=L(); d=ImageDraw.Draw(im)
    d.rectangle((8,2,15,23),fill=INK); d.rectangle((9,3,14,22),fill=(200,180,150))
    for y in (6,12,18): d.line((9,y,14,y),fill=(150,128,100))
    d.rectangle((6,0,17,3),fill=INK); d.rectangle((7,1,16,2),fill=(220,200,170))
    d.polygon([(4,23),(8,19),(15,19),(19,23)],fill=INK); d.polygon([(6,23),(9,20),(14,20),(17,23)],fill=(170,150,120))
    d.point((10,9),fill=(255,120,60)); d.point((13,15),fill=(255,120,60)); return im
def lm_stones():
    im=L(); d=ImageDraw.Draw(im)
    for x0,y0,w in ((1,10,5),(8,5,7),(17,9,5)):
        d.rectangle((x0,y0,x0+w,23),fill=INK); d.rectangle((x0+1,y0+1,x0+w-1,22),fill=STONE); d.line((x0+w-1,y0+1,x0+w-1,22),fill=STONED)
    d.rectangle((6,3,17,6),fill=INK); d.rectangle((7,4,16,5),fill=(176,170,176)); return im
def lm_pagoda():
    im=L(); d=ImageDraw.Draw(im); R=(200,60,60); W=(230,200,150)
    for y,hw in ((19,10),(13,8),(7,6)):
        d.rectangle((12-hw+2,y,11+hw-2,y+4),fill=INK); d.rectangle((12-hw+3,y+1,11+hw-3,y+4),fill=W)
        d.polygon([(12-hw,y+1),(12-hw+2,y-2),(11+hw-2,y-2),(11+hw,y+1)],fill=INK); d.polygon([(12-hw+1,y),(12-hw+3,y-1),(11+hw-3,y-1),(11+hw-1,y)],fill=R)
    d.line((11,0,11,4),fill=INK); d.line((12,0,12,4),fill=GOLD); d.rectangle((10,20,13,23),fill=INK); return im
def lm_fog():
    im=lm_house((140,140,160),(90,90,110)); d=ImageDraw.Draw(im); F=(220,224,232,200)
    for y,x0,x1 in ((8,0,10),(15,8,23),(19,0,14)): d.rectangle((x0,y,x1,y+1),fill=F)
    return im
def lm_hallway():
    im=L(); d=ImageDraw.Draw(im); P=(90,60,110)
    d.rectangle((2,4,21,23),fill=INK); d.rectangle((3,5,20,22),fill=P)
    d.ellipse((6,6,17,17),fill=INK); d.rectangle((6,11,17,22),fill=INK); d.ellipse((8,8,15,15),fill=(20,10,24)); d.rectangle((8,11,15,22),fill=(20,10,24))
    for x in (4,18): d.rectangle((x,8,x+1,20),fill=(130,100,150))
    d.point((11,13),fill=GOLD); d.point((12,13),fill=GOLD); return im
def lm_powerline():
    im=L(); d=ImageDraw.Draw(im); WOOD=(120,84,60)
    d.rectangle((10,3,13,23),fill=INK); d.rectangle((11,4,12,22),fill=WOOD)
    d.rectangle((4,5,19,7),fill=INK); d.rectangle((5,6,18,6),fill=WOOD)
    for x in (5,18): d.rectangle((x,4,x,5),fill=(200,200,210))
    d.line((0,9,5,6),fill=INK); d.line((18,6,23,9),fill=INK)
    d.polygon([(17,10),(20,13),(18,13),(21,17),(16,12),(18,12)],fill=(255,230,80)); return im
def lm_book():
    im=L(); d=ImageDraw.Draw(im)
    d.polygon([(1,8),(11,10),(12,10),(22,8),(22,20),(12,22),(11,22),(1,20)],fill=INK)
    d.polygon([(2,9),(11,11),(11,21),(2,19)],fill=(240,232,214)); d.polygon([(12,11),(21,9),(21,19),(12,21)],fill=(226,216,196))
    for y in (13,15,17): d.line((4,y-1,9,y),fill=(150,140,130)); d.line((14,y,19,y-1),fill=(150,140,130))
    d.line((16,1,20,8),fill=INK); d.line((17,1,21,8),fill=(60,180,90)); d.point((20,8),fill=INK); return im
def lm_estate():
    im=L(); d=ImageDraw.Draw(im); WALL=(226,218,200); ROOF=(70,76,96)
    d.rectangle((3,12,20,22),fill=INK); d.rectangle((4,13,19,21),fill=WALL)
    d.polygon([(0,13),(4,7),(19,7),(23,13)],fill=INK); d.polygon([(2,12),(5,8),(18,8),(21,12)],fill=ROOF)
    for x in (6,10,14): d.rectangle((x,15,x+2,18),fill=(150,110,70))
    d.rectangle((17,15,18,21),fill=INK); d.point((11,4),fill=(220,60,120)); return im
def lm_boat():
    im=L(); d=ImageDraw.Draw(im)
    d.polygon([(1,15),(22,15),(19,20),(4,20)],fill=INK); d.polygon([(3,16),(20,16),(18,19),(5,19)],fill=(236,236,240))
    d.line((3,17,19,17),fill=(60,110,190)); d.rectangle((11,3,12,15),fill=INK)
    d.polygon([(13,4),(20,13),(13,13)],fill=INK); d.polygon([(13,6),(18,12),(13,12)],fill=(240,230,200))
    d.rectangle((0,21,23,23),fill=(60,130,200)); d.line((2,22,6,22),fill=(150,200,240)); d.line((14,22,18,22),fill=(150,200,240)); return im
def lm_venice():
    im=L(); d=ImageDraw.Draw(im); B=(220,180,130)
    d.rectangle((0,16,23,23),fill=(50,110,150)); d.line((3,19,8,19),fill=(130,190,220)); d.line((14,21,20,21),fill=(130,190,220))
    d.pieslice((2,6,21,25),180,360,fill=INK); d.pieslice((4,8,19,23),180,360,fill=B); d.pieslice((7,11,16,20),180,360,fill=(50,110,150))
    d.rectangle((2,15,21,16),fill=INK)
    for x in (5,9,13,17): d.point((x,10),fill=INK)
    return im
LAND_D={
 1:{'D1':lm_bigben,'D2':lm_burning,'D3':lm_stonetower},
 2:{'D1':lm_cactus,'D2':lm_pillar,'D3':lm_stones},
 3:{'D1':lm_pagoda,'D2':lm_fog,'D3':lm_hallway},
 4:{'D1':lm_powerline,'D2':lm_book,'D3':lm_estate},
 5:{'D1':lm_boat,'D2':lm_venice,'D3':lm_colosseum},
}
for p,v in LAND_D.items():
    for k,fn in v.items(): fn().resize((96,96),Image.NEAREST).save(OUT+f'land{p}_{k}.png')
LAND={
 1:{'D':lambda:lm_tower((120,100,120),(150,40,60)),'Castle':lambda:lm_castle((90,70,100),(150,40,60))},
 2:{'D':lm_pillars,'Castle':lambda:lm_castle((150,130,110),(90,120,70))},
 3:{'D':lm_pyramid,'Castle':lambda:lm_castle((90,80,110),(200,170,60))},
 4:{'D':lambda:lm_house((220,200,170),(160,60,60)),'Castle':lambda:lm_house((200,190,220),(110,70,150))},
 5:{'D':lm_colosseum,'Castle':lambda:lm_castle((210,190,150),(200,150,50))},
}
for p,v in LAND.items():
    v['D']().resize((96,96),Image.NEAREST).save(OUT+f'land{p}_D.png')
    v['Castle']().resize((96,96),Image.NEAREST).save(OUT+f'land{p}_Castle.png')
