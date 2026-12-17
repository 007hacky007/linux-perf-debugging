#!/bin/sh
# vibe-monitor filters the vibration readings of 4,096 accelerometer channels (lines A-D, 1,024 channels each,
# 2,000 samples per second per channel), one 1-second block at a time, on one thread: a slow baseline tracker
# (EWMA, a = 0.99999), an envelope follower and a 4th-order band-pass (two biquads) per channel, in float32.
# Lines C and D have been stopped since the weekend, so their 2,048 channels read exactly 0. With zero input every
# filter state of those channels decays towards zero and ends in the subnormal (denormal) range below 1.2e-38,
# where it stays: a*y rounds back to y for the smallest subnormals, and the biquads settle in tiny limit cycles.
# The states are restored from the checkpoint /var/lib/vibe-monitor/baseline.dat at start (lines C and D are
# already around 1e-41, as after two days of decay). On this Skylake CPU an SSE multiply or add with a subnormal
# input or result takes a microcode assist (FP_ASSIST, raw event r1eca) of over 100 cycles, so the idle channels
# cost about 50 times as much as the busy ones: a block takes about 1.65 s instead of about 60 ms (IPC 0.10
# instead of 2.7) and the service falls further behind every second. The binary is built without -ffast-math
# (no FTZ/DAZ). vibe-historian and vibe-report are decoys.
set -e
mkdir -p /opt/vibe-monitor /var/lib/vibe-monitor /opt/vibe-historian /opt/vibe-report /var/lib/vibe-historian
cat > /opt/vibe-monitor/vibe-monitor.c <<'EOF2'
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define NCH 4096
#define PER_LINE 1024
#define SPS 2000
#define STATE "/var/lib/vibe-monitor/baseline.dat"

struct chan { float base, env, z1, z2, z3, z4, gain, peak; };
static struct chan ch[NCH];
static float energy[NCH];
static float sine[1024];
static uint32_t phase[NCH], step[NCH], rng = 2463534242u;
static const char *line_state[4] = {"running", "running", "stopped", "stopped"};

static const float A = 0.99999f, E = 0.995f;
static const float B0 = 0.0675f, B2 = -0.0675f, A1 = -1.6f, A2 = 0.865f;

static inline uint32_t xs(void) { rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5; return rng; }

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }

/* acquisition: one block of raw readings for one channel (stopped lines deliver zeros) */
static __attribute__((noinline)) void read_block(int c, float *buf)
{
    if (line_state[c / PER_LINE][0] == 's') { memset(buf, 0, SPS * sizeof(float)); return; }
    for (int i = 0; i < SPS; i++) {
        phase[c] += step[c];
        buf[i] = 0.4f * sine[(phase[c] >> 22) & 1023] + (float)(xs() & 0xffff) * 1.5e-6f - 0.05f;
    }
}

/* baseline, envelope and band-pass energy of one channel */
static __attribute__((noinline)) float filter_channel(struct chan *s, const float *buf)
{
    float base = s->base, env = s->env, z1 = s->z1, z2 = s->z2, z3 = s->z3, z4 = s->z4, acc = 0, pk = s->peak;
    for (int i = 0; i < SPS; i++) {
        float x = buf[i] * s->gain;
        base = A * base + (1.0f - A) * x;
        float d = x - base;
        env = E * env + (1.0f - E) * fabsf(d);
        float y = B0 * d + z1;
        z1 = -A1 * y + z2;
        z2 = B2 * d - A2 * y;
        float y2 = B0 * y + z3;
        z3 = -A1 * y2 + z4;
        z4 = B2 * y - A2 * y2;
        acc += y2 * y2;
        if (env > pk) pk = env;
    }
    s->base = base; s->env = env; s->z1 = z1; s->z2 = z2; s->z3 = z3; s->z4 = z4; s->peak = pk * 0.999f;
    return acc / SPS;
}

static void checkpoint(void)
{
    FILE *f = fopen(STATE ".new", "wb");
    if (!f) return;
    fwrite(ch, sizeof ch, 1, f);
    fclose(f);
    rename(STATE ".new", STATE);
}

int main(void)
{
    static float buf[SPS];
    for (int i = 0; i < 1024; i++) sine[i] = sinf(i * 6.2831853f / 1024);
    for (int c = 0; c < NCH; c++) { step[c] = 40000000u + 9973u * c; ch[c].gain = 1.0f; }
    FILE *f = fopen(STATE, "rb");
    if (f && fread(ch, sizeof ch, 1, f) == 1)
        printf("vibe-monitor: restored filter state of %d channels from %s\n", NCH, STATE);
    if (f) fclose(f);
    for (int l = 0; l < 4; l++)
        printf("vibe-monitor: line %c: %d channels, %s\n", 'A' + l, PER_LINE, line_state[l]);
    printf("vibe-monitor: %d channels at %d samples/s, 1 s blocks\n", NCH, SPS);
    fflush(stdout);
    double start = now(), t0 = start, worst = 0, busy = 0;
    long done = 0, win = 0;
    for (;;) {
        double due = start + done + 1;  /* block n is complete at start + n + 1 */
        double w = due - now();
        if (w > 0) usleep((useconds_t)(w * 1e6));
        double b0 = now();
        int alarms = 0;
        for (int c = 0; c < NCH; c++) {
            read_block(c, buf);
            energy[c] = filter_channel(&ch[c], buf);
            if (energy[c] > 0.05f) alarms++;
        }
        double bt = now() - b0;
        busy += bt;
        if (bt > worst) worst = bt;
        done++; win++;
        if (now() - t0 >= 10) {
            double lag = now() - (start + done);
            printf("vibe-monitor: last %.0f s: %ld blocks processed, avg %.0f ms per block, max %.0f ms, "
                   "lag %.1f s, %d channels over the alarm level\n",
                   now() - t0, win, busy / win * 1000, worst * 1000, lag, alarms);
            fflush(stdout);
            checkpoint();
            t0 = now(); win = 0; busy = 0; worst = 0;
        }
    }
}
EOF2
gcc -O2 -g -o /opt/vibe-monitor/vibe-monitor /opt/vibe-monitor/vibe-monitor.c -lm
rm -f /opt/vibe-monitor/vibe-monitor.c
python3 - <<'PY'
import random, struct
r = random.Random(4)
out = bytearray()
for c in range(4096):
    if c >= 2048:
        # lines C and D: two days of zero input; the states have decayed into the subnormal range
        v = [r.uniform(1.0, 9.0) * 1e-41, r.uniform(1.0, 9.0) * 1e-42] + [r.uniform(-9.0, 9.0) * 1e-42 for _ in range(4)]
        v += [1.0, r.uniform(1.0, 5.0) * 1e-42]
    else:
        v = [r.uniform(-0.06, -0.04), r.uniform(0.2, 0.3)] + [r.uniform(-0.01, 0.01) for _ in range(4)]
        v += [1.0, r.uniform(0.3, 0.4)]
    out += struct.pack("8f", *v)
open("/var/lib/vibe-monitor/baseline.dat", "wb").write(out)
PY
cat > /opt/vibe-historian/historian.py <<'PY'
import os, random, time
rnd = random.Random(3)
path = "/var/lib/vibe-historian/trend.log"
n, t0 = 0, time.monotonic()
while True:
    time.sleep(1)
    with open(path, "a") as f:
        f.write(f"{time.time():.0f} " + " ".join(f"{rnd.uniform(0, 1):.3f}" for _ in range(32)) + "\n")
    n += 1
    if os.path.getsize(path) > 50_000_000:
        os.truncate(path, 0)
    if time.monotonic() - t0 >= 60:
        print(f"vibe-historian: {n} trend rows stored in the last minute", flush=True)
        n, t0 = 0, time.monotonic()
PY
cat > /opt/vibe-report/report.py <<'PY'
import random, time
rnd = random.Random(5)
while True:
    time.sleep(60)
    print(f"vibe-report: shift report updated, {rnd.randint(0, 4)} machines flagged", flush=True)
PY
for s in vibe-historian vibe-report; do
    ln -sf /usr/bin/python3 /usr/local/bin/$s
done
systemd-run --quiet --unit=vibe-historian /usr/local/bin/vibe-historian /opt/vibe-historian/historian.py
systemd-run --quiet --unit=vibe-monitor /opt/vibe-monitor/vibe-monitor
systemd-run --quiet --unit=vibe-report /usr/local/bin/vibe-report /opt/vibe-report/report.py
