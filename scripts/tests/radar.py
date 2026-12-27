"""Radar distance and direction, also across the side edge. [seed]"""
import math,random
import sys
from helper import *

L=T.read_labels(OUT+'/caves/build/lander.lbl')
random.seed(seed()); m=Game(); m.go(5); n=wrong=across=0
hx=m.arr('persHomeX'); hy=[a|b<<8 for a,b in zip(m.arr('persY0'),m.arr('persY1'))]
for t in range(60):
    wx=random.randrange(128); wy=random.randrange(0,470)
    m.poke('worldX',wx); m.poke('worldY0',wy); m.poke('worldY1',wy>>8); m.poke('crashTimer',0); m.poke('fuelLevel',39)
    for v in('vecX0','vecX1','vecY0','vecY1','posX','posY'): m.poke(v,0)
    m.poke('gravityVec',0); m.poke('onPad',255)
    for i in range(5): m.mem[L['persDist']+i]=254; m.mem[L['persState']+i]=0
    pos=[]
    for f in range(5):   # one person a frame; remember where the ship was
        m.go(1,('radar',)); pos.append((m.peek('scanPerson'),m.peek('worldX'),m.wy()))
        if m.peek('crashTimer') or m.peek('worldX')!=wx or m.wy()!=wy: break
    else:
        for i in range(5):
            raw=(hx[i]-wx-17)%128; dx=raw-128 if raw>=64 else raw; dy=hy[i]-wy-25
            vis=(hx[i]-wx)%128<34 and 0<=hy[i]-wy<36
            a,b=abs(dx),abs(dy); d=max(a,b)+(min(a,b)+1)//2
            got=m.mem[L['persDist']+i]; n+=1
            if vis or d>91: ok=got==255
            elif d>=90: ok=True
            else:
                ang=math.atan2(dy,dx*1.75)/(2*math.pi)*16%16; e=abs(m.mem[L['persDir']+i]-ang); ok=abs(got-d)<=1 and min(e,16-e)<=.75
                across+= hx[i]-((wx+17)%128)!=dx
            wrong+=not ok
            if not ok and wrong<4: print('wrong',wx,wy,hx[i],hy[i],'d',d,'got',got,m.mem[L['persDir']+i])
print('checked',n,'wrong',wrong,'of these across the edge',across)
check(wrong<=1,'radar right (1 odd one allowed: the ship can be put inside rock)'); done()
