"""Build the lander test caves and run every test, four at a time.

    python scripts/tests/run.py [seed]

One test alone, after a build: python scripts/tests/rules.py. Pictures and
builds go to build/test. Nothing here plays sound or needs AppleWin.
"""
import subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
from helper import HERE, ROOT, build_all, seed

s = seed()
JOBS = [('rules',), ('intro',), ('tunnel',)] + [
    (t, str(s+k)) for t in ('timing', 'picture', 'wrap', 'radar') for k in range(2)]


def one(job):
    t = time.time()
    r = subprocess.run([sys.executable, f'{HERE}/{job[0]}.py', *job[1:]], cwd=ROOT, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return job, r.returncode, r.stdout, time.time()-t


build_all()
failed = 0
with ThreadPoolExecutor(4) as pool:
    for job, code, out, secs in pool.map(one, JOBS):
        print(f"--- {' '.join(job)}: {'FAILED' if code else 'passed'} ({secs:.0f} s)\n{out}", flush=True)
        failed += code != 0
print(f'{failed} of {len(JOBS)} failed' if failed else f'all {len(JOBS)} passed')
sys.exit(failed != 0)
