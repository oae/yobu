"""Whether other programs leave the machine to scripts/figures.sh. Beside whatever is measured the same small pieces of work are
done again and again. When others need the processors, the memory or the GPU, those take longer than they can."""
import itertools, mmap, os, statistics, subprocess, sys, time

FILE, GPU_FILE, EVERY = "/tmp/calm", "/tmp/calm-gpu", 0.02
PIECE = bytes(4 << 20)
# How many times as long as it can take each piece may take in the middle: some counting, four megabytes of new memory, a picture to the GPU and back.
# And how many milliseconds the first two may wait for a processor. With the GPU above its limit openings took up to 40 ms longer, below it they did not.
MOST, WAIT = [1.3, 1.15, 1.25], 0.05
patience = 0.0  # seconds left for doing again what was disturbed
at_work = []


def waited():
    return int(open("/proc/self/schedstat").read().split()[1]) / 1e6 if os.path.exists("/proc/self/schedstat") else 0


def work():
    """Milliseconds for the counting, for the memory, and of waiting for a processor."""
    was, a, n = waited(), time.perf_counter(), 0
    for i in range(20000):
        n += i * i
    b = time.perf_counter()
    with mmap.mmap(-1, len(PIECE)) as new:
        new[:] = PIECE
    c = time.perf_counter()
    return (b - a) * 1000, (c - b) * 1000, waited() - was


def start(seconds, gpu_env=None):
    """From here on it is known how calm it is. With `gpu_env` the GPU's part comes from host.c, which needs that."""
    global patience
    patience = float(seconds)
    at_work.append(subprocess.Popen(["python3", "-I", os.path.abspath(__file__)]))
    if gpu_env:
        at_work.append(subprocess.Popen(["/tmp/host"], env=gpu_env, stdout=open(GPU_FILE, "w")))


def pieces(file, began=0, ended=float("inf")):
    """What was found out from `began` to `ended`, one list for each kind of piece."""
    rows = [[float(x) for x in l.split()] for l in open(file).read().split("\n")[:-1]] if os.path.exists(file) else []
    return list(zip(*(r[1:] for r in rows if began - 0.1 <= r[0] <= ended + 0.1)))


def quickest():
    """The least each piece takes on this machine: now, or in an earlier run, whose values come in CALM."""
    now = [sorted(k)[len(k) // 50] for k in pieces(FILE)[:2] + pieces(GPU_FILE)]
    before = [float(x) for x in os.environ.get("CALM", "").split()]
    return [min(x for x in both if x) for both in itertools.zip_longest(now, before)]


def hindrance(began, ended, gpu):
    """How much others were in the way: 1 is the most that is let pass."""
    if any(p.poll() is not None for p in at_work):
        sys.exit("what tells whether the machine is calm has ended")
    then = pieces(FILE, began, ended) + (pieces(GPU_FILE, began, ended) if gpu else [])
    if len(then) < 3 + gpu or min(map(len, then)) < 4:
        return 9
    waits = then.pop(2)
    return max(statistics.fmean(waits) / WAIT, *(statistics.median(k) / least / most for k, least, most in zip(then, quickest(), MOST)))


def calmly(act, gpu=False):
    """What `act` found, and how much others were in its way: it is done again as long as that is too much and there is patience left."""
    global patience
    while True:
        began = time.monotonic()
        found = act()
        ended = time.monotonic()
        time.sleep(0.15)
        hindered = hindrance(began, ended, gpu)
        if hindered < 1 or patience <= 0:
            return found, round(hindered, 2)
        time.sleep(0.2)
        patience -= time.monotonic() - began


if __name__ == "__main__":
    with open(FILE, "w") as out:
        while True:
            print(time.monotonic(), *work(), file=out, flush=True)
            time.sleep(EVERY)
