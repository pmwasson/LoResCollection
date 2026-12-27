"""Time lander by running its real code in a 6502 emulator.

    python3 scripts\\landerTime.py [--passes N] [--input "PASS:STATE ..."]
        [--at X,Y] [--fuel N] [--top N] [--shot OUT.png] [--csv FILE]

Needs build\\lander.apple2 and its label file build\\lander.lbl (build.bat
makes both). Runs from $2000 as a IIe: the VBL flag ($C019), page flips,
paddle timers and speaker are modeled from the cycle count, so the game
really waits for the VBL here. ROM calls return at once.

A pass is one trip round the main loop, from page flip to page flip:
  work    cycles outside waitVBL: must be under FRAMES_PER_PASS x 17,030
  frames  video frames from flip to flip (60 per second)

--input   what is held from each pass on: thrust, radar, left, right, up, down,
          combined with +, or none; e.g. "0:none 40:thrust 80:thrust+right"
--at X,Y  start with worldX, worldY (signed: the view's top left pixel)
--fuel N  start with this much fuel (0..39)
--intro   start with the intro instead of skipping it
--shot    save the page showing after the last pass
--csv     work and frames of every pass

Memory refresh and the IIc / IIgs differences aren't modeled.
"""

import argparse
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from emu6502 import CPU                         # noqa: E402

LINE = 65
FRAME = LINE * 262                              # 17,030 cycles
BLANK = LINE * 70                               # 4,550 of them in vertical blank
PADDLE_CYCLES = 11                              # per paddle unit (0..255)
HEADER = 0x3A                                   # start2000.cfg's EXEHDR
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PALETTE = [                                     # imageConvert.py's
    0, 0, 0,        153, 3, 95,     66, 4, 225,     202, 19, 254,
    0, 115, 16,     127, 127, 127,  36, 151, 244,   170, 162, 255,
    79, 81, 1,      240, 92, 0,     127, 127, 127,  255, 133, 225,
    18, 202, 7,     206, 212, 19,   81, 245, 149,   255, 255, 255]
STATES = {'thrust', 'radar', 'left', 'right', 'up', 'down'}


def read_labels(path):
    labels = {}
    for line in open(path):
        m = re.match(r'al\s+([0-9A-Fa-f]+)\s+\.(\S+)', line)
        if m:
            labels.setdefault(m.group(2), int(m.group(1), 16))
    return labels


def read_procs(listing_labels):
    """Address -> name, for the procedures called with JSR"""
    byaddr = {}
    for name, addr in listing_labels.items():
        if not name.startswith('__'):
            byaddr.setdefault(addr, name)
    return byaddr


def parse_input(text):
    steps = []
    for item in (text or '').split():
        when, state = item.split(':')
        held = set() if state == 'none' else set(state.split('+'))
        if held - STATES:
            sys.exit('unknown input %s' % ', '.join(sorted(held - STATES)))
        steps.append((int(when), held))
    return sorted(steps, key=lambda s: s[0])


class Lander:
    def __init__(self, binary, labels):
        self.mem = bytearray(0x10000)
        self.mem[0xC100:] = b'\x60' * (0x10000 - 0xC100)    # ROM: all RTS
        self.mem[0xFBC0] = 0xE0                 # enhanced IIe
        self.mem[0xBF98] = 0xB3                 # MACHID: IIe, 128K
        data = open(binary, 'rb').read()[HEADER:]
        self.mem[0x2000:0x2000 + len(data)] = data
        self.L = labels
        self.held = set()
        self.intro = False                      # False: skip the intro
        self.page2 = False
        self.trigger = -10 ** 6
        self.flips = []                         # cycle of each page flip
        self.clicks = []                        # cycle of each speaker toggle
        self.cpu = CPU(self.mem, self.io_read, self.io_write)
        self.cpu.pc = 0x2000

    def paddle(self, low, high):
        return 0 if low in self.held else 255 if high in self.held else 128

    def io_read(self, addr):
        now = self.cpu.cycles
        if addr == 0xC019:                      # IIe: bit 7 = 0 in blank
            return 0 if now % FRAME < BLANK else 0x80
        if addr == 0xC01C:
            return 0x80 if self.page2 else 0
        if addr == 0xC061:
            return 0x80 if 'thrust' in self.held else 0
        if addr == 0xC062:
            return 0x80 if 'radar' in self.held else 0
        if addr in (0xC064, 0xC065):
            value = self.paddle('left', 'right') if addr == 0xC064 else self.paddle('up', 'down')
            return 0x80 if now - self.trigger < value * PADDLE_CYCLES else 0
        self.touch(addr)
        return 0

    def io_write(self, addr, value):
        self.touch(addr)

    def touch(self, addr):
        now = self.cpu.cycles
        if addr == 0xC070:
            self.trigger = now
        elif addr == 0xC030:
            self.clicks.append(now)
        elif addr in (0xC054, 0xC055):
            self.page2 = addr == 0xC055
            self.flips.append(now)

    def peek(self, name):
        return self.mem[self.L[name]]

    def poke(self, name, value):
        self.mem[self.L[name]] = value & 0xFF


def run(m, passes, inputs=(), at=None, fuel=None, each=None):
    """Run to the first flip, then this many passes. Returns a list of
    (work cycles, frames, {proc address: inclusive cycles})"""
    cpu, wait = m.cpu, m.L.get('waitVBL')
    while not m.flips:
        if cpu.pc == m.L.get('intro') and not m.intro:
            cpu.pc = m.L['introDone']
        cpu.step()
    if at:
        m.poke('worldX', at[0])
        m.poke('worldY0', at[1])
        m.poke('worldY1', at[1] >> 8)
    if fuel is not None:
        m.poke('fuelLevel', fuel)
    inputs = list(inputs)
    result, stack, procs = [], [], {}
    while len(result) < passes:
        while inputs and inputs[0][0] <= len(result):
            m.held = inputs.pop(0)[1]
        flips = len(m.flips)
        op, before = m.mem[cpu.pc], cpu.cycles
        if cpu.pc == m.L['quit']:
            sys.exit('the game quit (pass %d)' % len(result))
        cpu.step()
        if op == 0x20:
            stack.append((cpu.pc, before, cpu.sp))
        elif op == 0x60:
            while stack and stack[-1][2] < cpu.sp:
                target, start, _ = stack.pop()
                procs[target] = procs.get(target, 0) + cpu.cycles - start
        if len(m.flips) > flips:
            total = m.flips[-1] - m.flips[-2]
            frames = m.flips[-1] // FRAME - m.flips[-2] // FRAME
            result.append((total - procs.get(wait, 0), frames, procs))
            procs = {}
            if each:
                each(m, len(result))
    return result


def screenshot(m, path):
    from PIL import Image
    base = 0x800 if m.page2 else 0x400
    img = Image.new('P', (40, 48))
    img.putpalette(PALETTE)
    for row in range(48):
        text = row // 2
        addr = base + 0x80 * (text % 8) + 0x28 * (text // 8)
        for col in range(40):
            b = m.mem[addr + col]
            img.putpixel((col, row), b >> 4 if row & 1 else b & 15)
    img.resize((560, 384), Image.NEAREST).save(path)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--passes', type=int, default=600)
    ap.add_argument('--input')
    ap.add_argument('--at')
    ap.add_argument('--fuel', type=int)
    ap.add_argument('--top', type=int, default=3)
    ap.add_argument('--intro', action='store_true')
    ap.add_argument('--shot')
    ap.add_argument('--csv')
    ap.add_argument('--binary', default=os.path.join(ROOT, 'build', 'lander.apple2'))
    ap.add_argument('--labels', default=os.path.join(ROOT, 'build', 'lander.lbl'))
    args = ap.parse_args()
    if not os.path.exists(args.labels):
        sys.exit('no %s: build with build.bat' % args.labels)
    labels = read_labels(args.labels)
    byaddr = read_procs(labels)
    m = Lander(args.binary, labels)
    m.intro = args.intro
    at = tuple(int(v) for v in args.at.split(',')) if args.at else None
    result = run(m, args.passes, parse_input(args.input), at, args.fuel)

    work = [r[0] for r in result]
    frames = [r[1] for r in result]
    counts = {n: frames.count(n) for n in sorted(set(frames))}
    seconds = (m.flips[-1] - m.flips[0]) / (FRAME * 60)
    print('%d passes in %.1f s = %.1f per second' % (len(work), seconds, len(work) / seconds))
    print('work: average %d, min %d, max %d cycles (%.2f, %.2f, %.2f frames)' % (
        (sum(work) // len(work), min(work), max(work))
        + tuple(c / FRAME for c in (sum(work) / len(work), min(work), max(work)))))
    print('frames per pass: ' + ', '.join('%d x%d' % kv for kv in counts.items()))
    in_blank = sum(1 for f in m.flips if f % FRAME < BLANK)
    print('page flips in vertical blank: %d of %d' % (in_blank, len(m.flips)))
    total = {}
    for r in result:
        for a, n in r[2].items():
            total[a] = total.get(a, 0) + n
    show = lambda p, d: ', '.join('%s %d' % (byaddr.get(a, '$%04X' % a), n // d)
                                  for a, n in sorted(p.items(), key=lambda kv: -kv[1])[:10])
    print('average per pass: ' + show(total, len(work)))
    for i in sorted(sorted(range(len(work)), key=lambda i: -work[i])[:args.top]):
        print('pass %d: work %d: %s' % (i, work[i], show(result[i][2], 1)))
    if args.csv:
        with open(args.csv, 'w') as f:
            f.write('pass,work,frames\n')
            for i, (w, n, _) in enumerate(result):
                f.write('%d,%d,%d\n' % (i, w, n))
    if args.shot:
        screenshot(m, args.shot)


if __name__ == '__main__':
    main()
