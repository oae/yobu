"""Whether other programs leave the machine to scripts/figures.sh. Beside whatever is measured the same small pieces of work are
done again and again. When others need the processors, the memory or the GPU, those take longer than they can."""
import bisect, itertools, mmap, os, statistics, subprocess, sys, time

FILE, GPU_FILE, EVERY = "/tmp/calm", "/tmp/calm-gpu", 0.02
PIECE = bytes(4 << 20)
# How many times as long as it can take each piece may take in the middle: some counting, four megabytes of new memory, a picture to the GPU and back.
# And how many milliseconds the first two may wait for a processor. With the GPU above its limit openings took up to 40 ms longer, below it they did not.
MOST, WAIT = [1.3, 1.15, 1.25], 0.05
patience = 0.0  # seconds left for doing again what was disturbed
at_work, lists = [], {}
least, known = [], 0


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


def pieces(file):
    """All that was found out so far: when, and how long each kind of piece took."""
    if file not in lists and os.path.exists(file):
        lists[file] = [open(file), [], ""]
    if file not in lists:
        return []
    source, rows, rest = lists[file]
    *lines, lists[file][2] = (rest + source.read()).split("\n")
    rows += [[float(x) for x in line.split()] for line in lines]
    return rows


def quickest():
    """The least each piece takes on this machine: now, or in an earlier run, whose values come in CALM."""
    global least, known
    if time.monotonic() - known > 5:
        now = [sorted(k)[len(k) // 50] for k in list(zip(*pieces(FILE)))[1:3] + list(zip(*pieces(GPU_FILE)))[1:]]
        before = [float(x) for x in os.environ.get("CALM", "").split()]
        least, known = [min(x for x in both if x) for both in itertools.zip_longest(now, before)], time.monotonic()
    return least


def hindrance(began, ended, gpu):
    """How much others were in the way: 1 is the most that is let pass."""
    if any(p.poll() is not None for p in at_work):
        sys.exit("what tells whether the machine is calm has ended")
    then = []
    for file in [FILE, GPU_FILE][:1 + gpu]:
        rows = pieces(file)
        rows = rows[bisect.bisect_left(rows, [began - 0.1]):bisect.bisect_right(rows, [ended + 0.1])]
        if len(rows) < 4:
            return 9
        then += list(zip(*rows))[1:]
    waits = then.pop(2)
    return max(statistics.fmean(waits) / WAIT, *(statistics.median(k) / short / most for k, short, most in zip(then, quickest(), MOST)))


def calmly(act, gpu=False):
    """What `act` found, and how much others were in its way. It begins when it is calm, and is done again when it did not stay so. That may take a
    twentieth of the patience that is left, so that the first ones leave some for the others."""
    global patience
    began, most = time.monotonic(), patience / 20
    while True:
        while hindrance(time.monotonic() - 0.2, time.monotonic(), gpu) >= 1 and time.monotonic() - began < most:
            time.sleep(0.05)
        start = time.monotonic()
        found = act()
        ended = time.monotonic()
        time.sleep(0.15)
        hindered = hindrance(start, ended, gpu)
        if hindered < 1 or time.monotonic() - began >= most:
            patience -= start - began
            return found, round(hindered, 2)


if __name__ == "__main__":
    with open(FILE, "w") as out:
        while True:
            print(time.monotonic(), *work(), file=out, flush=True)
            time.sleep(EVERY)
