"""Exit barrier, pit, crashes, and going from cave to cave."""
import sys
from helper import *
m=Game(); m.go(5)
sg=lambda v:v-65536 if v>32767 else v
def st(t): print('%-32s'%t,'level',m.peek('level')+1,m.arr('persState'),'y',sg(m.wy()),'vy',sg(m.peek('vecY0')|m.peek('vecY1')<<8),'landed',m.peek('gravityVec')==0,'pad',m.peek('onPad'),'fuel',m.peek('fuelLevel'),'crash',m.peek('crashTimer'))
st('start')
m.put(23,60); lo=999; bounces=0; pv=0; cr=0
for i in range(480):
    m.poke('fuelLevel',39); m.go(1,('thrust',)); lo=min(lo,sg(m.wy())+22); v=m.peek('vecY1')
    if v==0 and pv: bounces+=1
    pv=v; cr|=m.peek('crashTimer')
st('pushing on the closed barrier'); check(bounces>2 and not cr and lo>19,'closed exit is solid, bounces, does no damage'); print('  highest ship top',lo,'bounces',bounces,'crash',cr); T.screenshot(m,shot('rules1'))
def land(x,y,n=170): m.put(x,y-3); m.go(n)
def rescue(stops):
    for x,y in stops: land(x,y)
rescue([(97,475),(97,391),(50,319),(22,275),(101,191),(70,139),(84,47)]); st('last one aboard')
m.put(23,60); m.go(200,('thrust',)); st('aboard'); check(m.peek('level')==0 and sg(m.wy())+22>19,'still shut with someone aboard')
rescue([(70,139)]); st('all safe'); check(m.arr('persState')==[3]*5,'all 5 safe'); T.screenshot(m,shot('rules2'))
m.put(23,75)
for i in range(600):
    m.go(1,('thrust',))
    if i==60: T.screenshot(m,shot('rules3'))
    if m.peek('level'): break
st('left after %d frames'%i); check(m.peek('level')==1,'the open exit leads to cave 2'); m.go(3); T.screenshot(m,shot('rules4'))
m.poke('fuelLevel',39); top=m.wy()
for i in range(400):
    m.go(1); top=min(top,m.wy())
    if m.peek('gravityVec')==0: break
st('fell back, coasted up %d'%(520-28-top)); m.poke('fuelLevel',20); check(top<520-28,'enters moving up'); m.go(200); st('resting'); check(m.peek('fuelLevel')==20 and m.peek('onPad')==255,'no fuel in the pit')
m.put(58,490,0,235)
for i in range(300):
    m.go(1)
    if m.peek('gravityVec')==0 or m.peek('crashTimer'): break
st('hard fall on the pit floor'); check(not m.peek('crashTimer') and m.peek('gravityVec')==0,'the pit floor is soft')
m.poke('fuelLevel',5); m.put(20,440,0,235)
for i in range(400):
    m.go(1)
    if m.peek('crashTimer'): break
st('crash before a pad'); check(m.peek('crashTimer')>0,'a hard landing elsewhere crashes')
while m.peek('crashTimer'): m.go(1)
st('back in the pit'); check(m.peek('fuelLevel')>=39 and m.wy()>450,'back in the pit with a full tank')
mir=lambda x: 122-x
rescue([(mir(x),y) for x,y in((97,475),(97,391),(57,319),(22,275),(101,191),(77,139),(84,47),(77,139))]); st('level 2 all safe'); T.screenshot(m,shot('rules5'))
m.put(mir(23),75)
for i in range(600):
    m.go(1,('thrust',))
    if m.peek('level')==0: break
m.go(20); st('after level 2'); check(m.peek('level')==0,'the last cave leads to the first'); done()
