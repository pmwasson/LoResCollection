"""Shared by the lander tests: builds the game on frozen caves, and pokes at it.

The caves are copies (cave1.png, cave2.png), so the tests keep working while
the real ones are being drawn. Each build is a whole copy of src in
build/test/NAME, so nothing here touches the game's own files.
"""
import os, sys, glob, shutil, subprocess
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(ROOT, 'build', 'test')
CAVES = [os.path.join(HERE, 'cave1.png'), os.path.join(HERE, 'cave2.png')]
sys.path.insert(0, os.path.dirname(HERE))
import landerTime as T


def build(name, caves):
    top = os.path.join(OUT, name)
    src, bld = os.path.join(top, 'src'), os.path.join(top, 'build')
    os.makedirs(src, exist_ok=True)
    os.makedirs(bld, exist_ok=True)
    for f in glob.glob(os.path.join(ROOT, 'src', '*.asm')) + glob.glob(os.path.join(ROOT, 'src', '*.cfg')):
        shutil.copy(f, src)
    with open(os.path.join(bld, 'landerMap.asm'), 'w') as f:
        subprocess.run([sys.executable, os.path.join(ROOT, 'scripts', 'genMap.py')] + caves, stdout=f, check=True)
    subprocess.run(['cl65', '-g', '-I', '../src', '--asm-include-dir', '../src', '-t', 'apple2', '-u', '__EXEHDR__',
                    '../src/lander.asm', 'apple2.lib', '-o', 'lander.apple2', '-C', '../src/start2000.cfg',
                    '-Ln', 'lander.lbl'], cwd=bld, check=True)


def build_all():
    """caves: as they are. roll: moved 32 columns sideways. tunnel: open through the sides."""
    from PIL import Image, ImageChops
    os.makedirs(OUT, exist_ok=True)
    a = Image.open(CAVES[0]).convert('RGB')
    roll, tunnel = os.path.join(OUT, 'roll.png'), os.path.join(OUT, 'tunnel.png')
    ImageChops.offset(a, 32, 0).save(roll)
    for y in range(296, 316):
        for x in list(range(0, 44)) + list(range(116, 128)):
            a.putpixel((x, y), (0, 0, 0))
    a.putpixel((16, 275), (0, 0, 0))        # one person moves to the tunnel's floor
    a.putpixel((8, 315), (240, 92, 0))
    a.save(tunnel)
    build('caves', CAVES)
    build('roll', [roll])
    build('tunnel', [tunnel])


def shot(name):
    return os.path.join(OUT, name + '.png')


def seed():
    return int(sys.argv[1]) if len(sys.argv) > 1 else 1


def check(ok, what):
    print('ok   ' if ok else 'WRONG', what)
    if not ok:
        check.failed = True
check.failed = False


def done():
    sys.exit(1 if check.failed else 0)


class Game(T.Lander):
    def __init__(self, name='caves'):
        bld = os.path.join(OUT, name, 'build')
        self.lb = T.read_labels(os.path.join(bld, 'lander.lbl'))
        super().__init__(os.path.join(bld, 'lander.apple2'), self.lb)
        self.key = 0

    def io_read(self, a):
        if a == 0xC000: return self.key
        if a == 0xC010: self.key &= 0x7f
        return super().io_read(a)

    def io_write(self, a, v):
        if a == 0xC010: self.key &= 0x7f
        super().io_write(a, v)

    def arr(self, n, k=5): return list(self.mem[self.lb[n]:self.lb[n]+k])

    def wy(self): return self.peek('worldY0') | self.peek('worldY1') << 8

    def put(self, shipx, feety, vx=0, vy=0):
        """In the air: the ship's left column, the row of its feet."""
        self.poke('worldX', shipx-14)
        y = feety-27
        self.poke('worldY0', y); self.poke('worldY1', y >> 8)
        for v in ('posX', 'posY'): self.poke(v, 0)
        for n, v in (('vecX', vx), ('vecY', vy)): self.poke(n+'0', v); self.poke(n+'1', v >> 8)
        self.poke('gravityVec', 3+self.peek('aboard')); self.poke('onPad', 255)

    def go(self, n, held=()): return T.run(self, n, [(0, set(held))])
