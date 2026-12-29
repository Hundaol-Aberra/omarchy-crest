"""Stream ten bass-to-treble levels from the default output monitor."""
import array
import ctypes as c
import math
import signal
import subprocess
import sys

N = 512
# 16 kHz / 512 = 31.25 Hz per bin. Ignore DC.
edges = (1, 3, 5, 8, 13, 21, 34, 55, 89, 144, 257)
window = [math.sin(math.pi * i / N) ** 2 for i in range(N)]
samples = (c.c_double * N)()
bins = (c.c_double * (N + 2))()
fft = c.CDLL('libfftw3.so.3')
fft.fftw_plan_dft_r2c_1d.argtypes = [c.c_int, c.c_void_p, c.c_void_p, c.c_uint]
fft.fftw_plan_dft_r2c_1d.restype = c.c_void_p
fft.fftw_execute.argtypes = [c.c_void_p]
fft.fftw_execute.restype = None
plan = fft.fftw_plan_dft_r2c_1d(N, samples, bins, 64)  # FFTW_ESTIMATE
if not plan:
    raise RuntimeError("Cannot create spectrum transform")


def levels(frame):
    for i, value in enumerate(frame):
        samples[i] = value * window[i]
    fft.fftw_execute(plan)
    out = []
    for low, high in zip(edges, edges[1:]):
        energy = sum(bins[j] ** 2 for j in range(2 * low, 2 * high))
        # Logarithmic amplitude with a modest treble lift.
        db = 10 * math.log10(max(energy, 1) / (N * 32768 / 4) ** 2)
        out.append(round(max(0, min(1, (db + 66 + len(out) * 1.4) / 62)), 3))
    return out


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    command = ["parec", "--device=@DEFAULT_MONITOR@", "--raw", "--format=s16le",
               "--channels=1", "--rate=16000", "--latency-msec=32",
               "--client-name=Notch spectrum"]
    with subprocess.Popen(command, stdout=subprocess.PIPE) as monitor:
        try:
            while len(data := monitor.stdout.read(N * 2)) == N * 2:
                print(*levels(array.array("h", data)), flush=True)
        finally:
            monitor.terminate()


if __name__ == "__main__":
    main()
