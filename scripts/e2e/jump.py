"""kit/clang lets no jump go so far that the distance has the bytes of a system call in it: makes code with each such distance, sees that
clang alone writes these bytes, and that they are gone with it."""
import os, re, subprocess, sys, tempfile

BAD = re.compile(rb"\x0f[\x80-\x8f](\x0f[\x05\x34]|\xcd[\x2d\x2e])\0\0")
KIT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../kit/clang")
CLANG = os.environ.get("YOBU_CLANG") or os.environ.get("BLOOD_CC") or "clang"
HOLE = 'call void asm sideeffect ".skip %d, 0xcc", ""()'


def code(size):
    """A function that jumps over about this many bytes. In the middle is another block, where a `nop` finds a place."""
    return f"""target triple = "x86_64-unknown-linux-gnu"
define void @f(i1 %a, i1 %b) {{
  br i1 %a, label %one, label %end, !prof !0
one:
  {HOLE % (size - 256)}
  br i1 %b, label %two, label %three
two:
  {HOLE % 128}
  br label %three
three:
  {HOLE % 128}
  br label %end
end:
  ret void
}}
!0 = !{{!"branch_weights", i32 9, i32 1}}
"""


def built(by, work, size):
    with open(f"{work}/a.ll", "w") as f:
        f.write(code(size))
    with_kit = by == KIT
    subprocess.run([by, *([] if with_kit else ["--no-default-config"]), "-c", "-O2", "--target=x86_64-unknown-linux-gnu", "-o", f"{work}/a.o", f"{work}/a.ll"],
                   check=True, env={**os.environ, "YOBU_CLANG": CLANG})
    with open(f"{work}/a.o", "rb") as f:
        return f.read()


with tempfile.TemporaryDirectory() as work:
    for far in 0x050F, 0x340F, 0x2DCD, 0x2ECD:
        size = next((far - n for n in range(40) if BAD.search(built(CLANG, work, far - n))), None)
        if size is None:
            sys.exit(f"no jump went {far:#x} far: this test sees nothing any more")
        if BAD.search(built(KIT, work, size)):
            sys.exit(f"kit/clang left a jump that goes {far:#x} far")
print("no jump has the bytes of a system call in it")
