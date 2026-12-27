"""Is every pixel of the cave on the screen what the PNG says? [seed]"""
import random
import sys
from helper import *

L=T.read_labels(OUT+'/caves/build/lander.lbl')

from PIL import Image
seed=seed(); random.seed(seed)
D=[5,20,30,11,25,2,16,28,8,22,0,14,31,18,6,26]
class M: pass
maps=[]
for f in CAVES:
    im=Image.open(f).convert('RGB'); P=im.load(); a=M(); a.h=im.size[1]
    a.rock=[[P[x,y] not in((0,0,0),(240,92,0),(206,212,19)) for x in range(128)] for y in range(a.h)]
    a.green=[[P[x,y]==(18,202,7) for x in range(128)] for y in range(a.h)]
    a.yel=[[P[x,y]==(206,212,19) for x in range(128)] for y in range(a.h)]
    maps.append(a)
fold=lambda a,y: y%4 if y<0 else a.h-4+y%4 if y>=a.h else y
sg=lambda v:v-65536 if v>32767 else v
tot=bad=0; missed=[]; worst=0
starts=[[(23,60),(23,45),(60,120),(20,240),(60,195),(60,290),(60,460)],[(99,60),(99,45),(58,515),(58,500),(60,120),(60,460)]]
for trial in range(4):
    lv=(trial+seed)%2; a=maps[lv]; m=Game(); m.go(3)
    if lv:
        for k in range(5): m.poke('persState',0)
        m.poke('level',0); m.poke('worldX',9); m.poke('worldY1',255); m.poke('worldY0',200); m.poke('gravityVec',3); m.go(3); assert m.peek('level')==1
    m.put(*random.choice(starts[lv])); m.go(8)
    opened=False; view=[None]; o=m.cpu.step; dc=L['detectCollision']
    def step():
        if m.cpu.pc==dc: view[0]=(m.peek('worldX'),sg(m.wy()),m.peek('refreshExit'),m.peek('level'))
        o()
    m.cpu.step=step
    openAt=random.choice([30,90,150]); 
    def each(m,n):
        global tot,bad
        if n%60==0: m.poke('fuelLevel',39)
        if n==openAt:   # as peopleTick does it
            m.poke('safeCount',5)
            m.mem[L['floorY1']+5]=0x7f; m.poke('refreshExit',2)
            for i in range(5): m.mem[L['persState']+i]=3
        if m.peek('crashTimer') or n<3 or view[0][2]: return
        x0,y0,_,l=view[0]
        if l!=m.peek('level') : return
        A=maps[l]; closed=m.mem[L['floorY1']+5]!=0x7f
        if n in(openAt,openAt+1): return
        x0=x0-256 if x0>127 else x0
        p=0x800 if m.page2 else 0x400; w=0; ww=[]
        for r in range(8,44):
            for c in range(2,36):
                if 16<=c<=21 and 28<=r<=37: continue
                b=m.mem[p+0x80*((r//2)%8)+0x28*(r//16)+c]; v=b>>4 if r&1 else b&15
                X=(x0+c-2)%128; y=y0+r-8; Y=fold(A,y)
                if 0<=y<A.h and A.yel[y][X] and (y>A.h//2 or closed): t=13
                elif 0<=y<A.h and A.green[y][X]: t=12
                elif A.rock[Y][X]: t=(1,8)[l]
                elif y%4==1 and X%32==D[(y>>2)&15]: t=5
                else: t=7
                if v!=t and v not in(9,11,6) and not(t in(7,5,1,8) and v in(12,15,0)) : w+=1; ww.append((c,r,v,t))
        dim=[q for q in ww if q[2]==8]   # the radar's fading blips, 2 at most
        if 'radar' in m.held and len(dim)<=2: w-=len(dim)
        tot+=1; bad+=w>0
        if w and bad<9: print('bad',l,n,x0,y0,w,'column, row, color, expected:',ww,'pad',m.peek('onPad'),'button',sorted(m.held),'people',m.arr('persState'))
    inp=[(p,set(['thrust']*(random.random()<.75)+random.sample(['left','right','up','down'],random.randint(0,2))+['radar']*(random.random()<.5))) for p in range(0,500,25)]
    r=T.run(m,500,inp,None,None,each)
print('seed',seed,'frames checked',tot,'wrong pictures',bad)
check(bad<=1,'pictures match (a single landing bump over a house is known)'); done()
