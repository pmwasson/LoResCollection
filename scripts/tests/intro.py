"""Title and intro: length, timing, skipping, Esc."""
import sys
from helper import *

L=T.read_labels(OUT+'/caves/build/lander.lbl')

from PIL import Image
m=Game(); m.intro=True; shots=[]; w=[]; clicks=[]
want=[40,95,125,170,200,215,235,250,300,340,385,400]
def each(m,n):
    if n in want: T.screenshot(m,shot('frame')); shots.append(Image.open(shot('frame')).convert('RGB').resize((400,274),0))
n=0; r=[]
g0=L['startGame']; o=m.cpu.step; end=[None]
def step():
    if m.cpu.pc==g0 and end[0] is None: end[0]=len(m.flips)
    o()
m.cpu.step=step
r=T.run(m,470,[(0,set())],None,None,each)
w=[(a,f) for a,f,_ in r[:end[0]-2]]
print('intro frames',end[0],'= %.1f s'%(end[0]/60),'late',sum(f!=1 for _,f in w),'most work',max(a for a,_ in w),'level',m.peek('level'),'y',m.wy())
check(all(f==1 for _,f in w),'intro: no late frames')
im=Image.new('RGB',(4*410,3*284),(70,70,70))
for i,s in enumerate(shots): im.paste(s,((i%4)*410,(i//4)*284))
im.save(shot('intro'))
# skipping, any time, by key or button; Esc; a button held from the start doesn't
for at,how in((5,'key'),(130,'key'),(130,'button'),(300,'button'),(330,'key')):
    m=Game(); m.intro=True; hit=[None]; o2=m.cpu.step
    def st2():
        if m.cpu.pc==g0 and hit[0] is None: hit[0]=(len(m.flips),m.cpu.sp)
        o2()
    m.cpu.step=st2
    def e(m,n):
        if n==at and how=='key': m.key=0xA0
        if how=='button': m.held={'thrust'} if n>=at else set()
    T.run(m,at+12,[],None,None,e); check(hit[0] is not None and hit[0][0]<=at+4,'skipped'); print(how,'at',at,'game started at flip',hit[0],'black margins',not any(m.mem[p+0x80*(i%8)+0x28*(i//8)+c] for p in(0x400,0x800) for i in range(4,21) for c in(0,1,36)))
m=Game(); m.intro=True; hit=[None]; o=m.cpu.step
def st():
    for n in('startGame','monitor'):
        if m.cpu.pc==L[n] and hit[0] is None: hit[0]=(n,len(m.flips))
    o()
m.cpu.step=st; m.held={'thrust'}
T.run(m,120,[(0,{'thrust'})]); check(hit[0] is None,'a button held from boot does not skip'); m.go(3); m.go(3,('thrust',)); check(hit[0] is not None,'let go and pressed again, it does')
m=Game(); m.intro=True; hit[0]=None; o=m.cpu.step; m.cpu.step=st
def e(m,n):
    if n==50: m.key=0x9B
try:
    n=0
    m.key=0
    while hit[0] is None and n<3_000_000:
        if len(m.flips)==50: m.key=0x9B
        m.cpu.step(); n+=1
finally: check(hit[0] and hit[0][0]=='monitor','Esc quits')
done()
