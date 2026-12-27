"""Flying and walking across the side edge."""
import sys
from helper import *
H=lambda: Game('tunnel')
lb=H().lb
for way in('right','left'):
    m=H(); m.go(5); m.put(60,309); laps=0; last=m.peek('worldX'); seen=set(); taken=False
    def fly():
        m.poke('fuelLevel',39); y=m.wy()+27; m.go(1,('thrust',way) if y>309 else (('thrust',way,'down') if y<306 else (way,)))
    for k in range(3000):
        fly(); x=m.peek('worldX'); seen.add(m.peek('miniShipCol')); 
        if abs(x-last)>64: laps+=1
        if x==110 and not taken: T.screenshot(m,shot('lap')); taken=True
        last=x
        if laps==3: break
    print(way,'laps',laps,'frames',k,'mini map columns',sorted(seen))
    for k in range(900):
        if 50<=(m.peek('worldX')+14)%128<=56: break
        fly()
    m.poke('vecX0',0); m.poke('vecX1',0); m.poke('fuelLevel',10); m.go(200); check(laps==3,way+': 3 laps'); check(m.peek('onPad')!=255 and m.peek('fuelLevel')>10,way+': pad refuels'); print('  then on pad',m.peek('onPad'),'fuel',m.peek('fuelLevel'))
# someone near the right edge, the ship landed across it: does he come the short way?
m=H(); m.go(5); 
def setp(i,x,lo,hi):
    for n,v in(('persHomeX',x),('persX',x),('persMin',lo),('persMax',hi),('persY0',319-256),('persY1',1)): m.mem[lb[n]+i]=v
setp(0,8,0,40); m.put(124,316); m.go(150); print('short way, ship at',(m.peek('worldX')+14)%128,'landed',m.peek('gravityVec')==0,'state',m.arr('persState'),'x',m.arr('persX')[0])

def go(ship,px):
    m=H(); m.go(5); i=[k for k in range(5) if m.mem[lb['persY0']+k]==315-256][0]
    lo,hi=m.mem[lb['persMin']+i],m.mem[lb['persMax']+i]; m.mem[lb['persX']+i]=px
    m.put(ship,313); path=[]
    for k in range(200):
        m.go(1); x=m.mem[lb['persX']+i]
        if not path or path[-1]!=x: path.append(x)
        if m.mem[lb['persState']+i]: break
    check(m.mem[lb['persState']+i]!=0,'came aboard'); print('floor',lo,'to',hi,'| ship',(m.peek('worldX')+14)%128,'from',px,'state',m.mem[lb['persState']+i],'steps',len(path)-1,'end',path[-1])
go(121,8); go(3,125); go(30,125); go(125,1); go(121,30); go(20,8)
done()
