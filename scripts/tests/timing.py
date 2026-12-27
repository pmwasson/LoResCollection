"""Random flying: does any frame take too long? [seed]"""
import random
import sys
from helper import *

L=T.read_labels(OUT+'/caves/build/lander.lbl')
seed=seed(); random.seed(seed); work=[];miss=0;big=[];crashes=0;tot=0
for trial in range(4):
    m=Game(); m.go(5)
    x,y=random.choice([(60,460),(60,420),(60,360),(60,290),(50,240),(60,195),(30,155),(60,115),(108,60),(90,35)]); m.put(x,y); m.go(5)
    inp=[];p=0
    while p<900:
        s=set()
        if random.random()<.75: s.add('thrust')
        if random.random()<.6: s.add('radar')
        if random.random()<.6: s.add(random.choice(['left','right']))
        if random.random()<.5: s.add(random.choice(['up','up','down']))
        inp.append((p,s)); p+=random.randint(5,50)
    info=[]
    def each(m,n):
        if n%60==0 and m.peek('fuelLevel')<10: m.poke('fuelLevel',30)
        info.append(m.peek('crashTimer'))
    r=T.run(m,900,inp,None,None,each)
    for i,(w,f,pr) in enumerate(r):
        tot+=1
        respawn= any(info[j]==0 and j and info[j-1]==1 for j in(i,i+1,i-1) if j<len(info)) 
        if respawn: crashes+= info[i]==0 and i>0 and info[i-1]==1; continue
        if f!=1: miss+=1
        big.append((w,pr))
big.sort(key=lambda t:-t[0]); by=T.read_procs(L)
print('seed',seed,'frames',tot,'crashes',crashes,'missed (not respawns)',miss,'avg',sum(b[0] for b in big)//len(big),'worst',[b[0] for b in big[:4]])
print('   ',', '.join('%s %d'%(by.get(a,'?'),n) for a,n in sorted(big[0][1].items(),key=lambda k:-k[1])[:16]))
check(miss==0,'no missed frames'); done()
