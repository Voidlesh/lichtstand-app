# Erzeugt Himmel und Landschaft der App aus Rauschen, ohne fremde Bilder. Braucht numpy und Pillow. Aufruf: kulissen.py <Zielordner>
import numpy as np
from PIL import Image, ImageFilter
rng=np.random.default_rng(11)
def noise(h,w,sy,sx,seed):
    r=np.random.default_rng(seed); gy,gx=int(h/sy)+3,int(w/sx)+3
    g=Image.fromarray((r.random((gy,gx))*255).astype('uint8')).resize((int(gx*sx),int(gy*sy)),Image.BICUBIC)
    return np.asarray(g,dtype=float)[:h,:w]/255
def fbm(h,w,sy,sx,seed,octaves=7,gain=.52):
    t=np.zeros((h,w));a=1;n=0
    for o in range(octaves):
        if sy<2 or sx<2: break
        t+=a*noise(h,w,sy,sx,seed+o);n+=a;a*=gain;sy/=2;sx/=2
    return t/n
def smooth(x,a,b): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def mix(a,b,t): return a+(b-a)*t[...,None]
W,H=1206,1200
# Wolken: Deckkraft + Licht. Verzerrung gibt die gerissenen Ränder.
def clouds(seed,low,high,flat=2.6):
    y,x=np.mgrid[0:H,0:W]
    wx=fbm(H,W,240,380,seed+50,5)-.5; wy=fbm(H,W,240,380,seed+90,5)-.5
    big=fbm(H+200,W+200,190,190*flat,seed)
    yy=np.clip(y+wy*150+60,0,H+199).astype(int); xx=np.clip(x+wx*210+90,0,W+199).astype(int)
    d=big[yy,xx]; lit=np.roll(d,-26,axis=0)-d
    return smooth(d,low,high), np.clip(.5+lit*3.2,0,1)
def hexc(s): return np.array([int(s[i:i+2],16) for i in (0,2,4)],float)
def sky(name,top,mid,bottom,cloud,shade,low,high,seed,strength=.95):
    v=np.linspace(0,1,H)[:,None]*np.ones((1,W))
    base=mix(np.broadcast_to(hexc(top),(H,W,3)),hexc(mid),smooth(v,0,.5)); base=mix(base,hexc(bottom),smooth(v,.35,1))
    d,l=clouds(seed,low,high)
    c=mix(np.broadcast_to(hexc(shade),(H,W,3)),hexc(cloud),l)
    out=base+(c-base)*(d*strength)[...,None]
    im=Image.fromarray(np.clip(out,0,255).astype('uint8')).resize((804,800),Image.LANCZOS); im.save(name,quality=84); return im
import sys,os
out=sys.argv[1]; os.makedirs(out,exist_ok=True)
sky(f'{out}/HimmelBedeckt.jpg','3d4258','4b4756','3c3638','807b93','3a3946',.40,.66,3)
sky(f'{out}/HimmelKlar.jpg','2a4a78','4672a0','55708c','b9cde2','5d7d9f',.56,.80,21,.75)
sky(f'{out}/HimmelAbend.jpg','33375c','6a4a63','8a5644','d08d72','4a3a50',.44,.72,37,.85)
sky(f'{out}/HimmelNacht.jpg','14192f','20263f','2a2d42','4c5474','1b2036',.48,.76,55,.8)
# Landschaft für „Erholung“: Himmel, Dunst, Hügelketten, Wiese.
def land(name):
    d,l=clouds(71,.46,.74,3.4)
    v=np.linspace(0,1,H)[:,None]*np.ones((1,W))
    img=mix(np.broadcast_to(hexc('34507a'),(H,W,3)),hexc('8fa6b8'),smooth(v,0,.52))
    img=mix(img,hexc('d9b48f'),smooth(v,.30,.56)*.65)
    c=mix(np.broadcast_to(hexc('70809a'),(H,W,3)),hexc('f0dccb'),l); img=img+(c-img)*(d*.8)[...,None]
    x=np.arange(W)
    cols=['6f86a0','55768a','416a6b','33604f','274f38','1d3f2b']
    for i,cc in enumerate(cols):
        f=i/(len(cols)-1); y0=.44+.075*i
        r=fbm(4,W,4,520/(1+i*.35),300+i*17,6,.42)[0]
        ridge=(y0+(r-.5)*(.20-.015*i))*H
        yy=np.arange(H)[:,None]; m=smooth(yy-ridge[None,:],0,3+2*(1-f))
        tex=fbm(H,W,60-7*i,260-20*i,500+i,5,.6)
        depth=np.clip((yy-ridge[None,:])/(H*.16),0,1)
        light=(tex-.5)*(38+50*f)+22*(1-depth)
        col=hexc(cc)+light[...,None]*np.array([1,1.05,.75])
        haze=(1-f)*.45*(1-depth*.4); col=mix(col,hexc('b9b8b4'),np.broadcast_to(haze,(H,W)))
        img=img+(col-img)*m[...,None]
    im=Image.fromarray(np.clip(img,0,255).astype('uint8')).filter(ImageFilter.GaussianBlur(.8)).resize((804,800),Image.LANCZOS); im.save(name,quality=84)
land(f'{out}/Landschaft.jpg')
