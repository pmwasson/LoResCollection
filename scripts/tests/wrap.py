"""The same flight in a cave moved 32 columns must look the same. [seed]"""
import random
import sys
from helper import *
seed=seed(); random.seed(seed)
def rec(dirn,off,start,inp,n):
    m=Game(dirn); lb=m.lb; m.go(5); x,y=start; m.put(x,y); m.poke('worldX',(x-14+off)%128); out=[]
    m.go(4)
    def each(m,k):
        if k%60==0: m.poke('fuelLevel',39)
        p=0x800 if m.page2 else 0x400
        out.append((bytes(b for r in range(4,22) for b in m.mem[p+0x80*(r%8)+0x28*(r//8)+2:p+0x80*(r%8)+0x28*(r//8)+36]),bytes(m.mem[lb['persState']:lb['persState']+5]),m.peek('onPad'),m.peek('fuelLevel'),m.wy()))
    T.run(m,n,inp,None,None,each); return out
tot=bad=0; st=set()
for trial in range(5):
    start=random.choice([(20,490),(97,472),(110,472),(97,388),(112,388),(50,312),(22,270),(101,186),(70,132),(84,42)]) if trial>1 else random.choice([(93,472),(112,472),(100,388),(113,388),(101,188)])
    inp=[(p,set(['thrust']*(random.random()<.5)+random.sample(['left','right','up','down'],random.randint(0,2)))) for p in range(110,450,20)]
    if trial<2: inp=[]
    inp=[(0,set())]+inp
    a=rec('caves',0,start,inp,450); b=rec('roll',32,start,inp,450)
    for i,(p,q) in enumerate(zip(a,b)):
        tot+=1; bad+=p!=q; st|={tuple(p[1])}
        if p!=q and bad<3: print('differs',trial,start,i,[u==v for u,v in zip(p,q)])
print('seed',seed,'frames',tot,'different',bad,'people states seen',len(st))
check(bad==0,'moved cave plays the same'); done()
