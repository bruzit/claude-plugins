"""Drives `countersign serve` on a real pseudo-terminal: prints what went wrong and exits 1, or nothing."""
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], sys.argv[1:])
signal.alarm(60)
seen = b""


def resize(rows, columns):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, columns, 0, 0))


def pump(seconds):
    global seen
    if select.select([fd], [], [], seconds)[0]:
        try:
            seen += os.read(fd, 65536)
        except OSError:
            return False
    return True


def expect(text):
    """Waits for the text behind what was found before."""
    global seen
    end = time.monotonic() + 20
    while text not in seen:
        if time.monotonic() > end or not pump(0.1):
            sys.exit(f"not in the terminal: {text!r}")
    before, seen = seen.split(text, 1)
    return before


def hold(key, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        os.write(fd, key)
        pump(0.02)


def echo():
    return bool(termios.tcgetattr(fd)[3] & termios.ECHO)


resize(24, 60)
expect(b"Master password: ")
os.write(fd, b"CANARY-PASSWORD\n")
expect(b"Plan ")
review = expect(b"Apply? ").decode()
if max(len(line) for line in re.split(r"\r?\n", "Plan " + review)) >= 60:
    sys.exit(f"the review is wider than the terminal: {review}")
if not echo():
    sys.exit("no echo at the question")
expect(b"\a")
os.write(fd, b"y\n")
hold(b"y", 1.5)
expect(b"any key hides it")
# Neither the key held so far nor a new size hides the value.
resize(30, 100)
end = time.monotonic() + 1
while time.monotonic() < end:
    pump(0.1)
if b"\x1b[?1049l" in seen:
    sys.exit("hidden without a key")
os.write(fd, b" ")
expect(b"\x1b[?1049l")
expect(b"done.")
if not echo():
    sys.exit("no echo after the value")
os.write(fd, b"q\n")
expect(b"Your vault is locked.")
while pump(1):
    pass
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
