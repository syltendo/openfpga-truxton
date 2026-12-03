#!/usr/bin/env python3
"""Compare the parity-bench trace sets (original vs extracted DUT).

bus/vid/frm must be byte-identical. For audio, strict identity is tried
first; if that fails, the minimal constant sample offset that makes the
two sequences equal over their whole overlap is reported (the extraction
moves the OPL2 gain stage across clock domains, so a constant offset of
the final-sample sequence is the documented acceptable outcome -- any
other divergence is a failure).
"""
import sys, os

def load(d, name):
    with open(os.path.join(d, name), "rb") as f:
        return f.read()

def first_diff(a, b):
    n = min(len(a), len(b))
    for i in range(n):
        if a[i] != b[i]:
            return i
    return n if len(a) != len(b) else -1

def main():
    d = sys.argv[1] if len(sys.argv) > 1 else "."
    ok = True
    for stream, rec in [("bus", 8), ("vid", 8), ("frm", 8)]:
        a = load(d, f"orig_{stream}.bin")
        b = load(d, f"extr_{stream}.bin")
        i = first_diff(a, b)
        verdict = "IDENTICAL" if i == -1 else f"DIVERGE at byte {i} (record {i // rec})"
        if i != -1:
            ok = False
        print(f"{stream}: orig {len(a)//rec} records, extr {len(b)//rec} records -> {verdict}")
        if i != -1:
            s = max(0, i - i % rec)
            print(f"   orig[{s//rec}] = {a[s:s+rec].hex()}  extr[{s//rec}] = {b[s:s+rec].hex()}")

    a = load(d, "orig_aud.bin")
    b = load(d, "extr_aud.bin")
    sa = [a[i:i+2] for i in range(0, len(a) - 1, 2)]
    sb = [b[i:i+2] for i in range(0, len(b) - 1, 2)]
    print(f"aud: orig {len(sa)} samples, extr {len(sb)} samples")
    if sa == sb:
        print("aud: IDENTICAL (offset 0)")
    else:
        found = None
        for off in range(-8, 9):
            if off == 0:
                continue
            if off > 0:   # extr starts `off` samples later
                x, y = sa, sb[off:]
            else:
                x, y = sa[-off:], sb
            n = min(len(x), len(y))
            if n > 0 and x[:n] == y[:n]:
                found = off
                break
        if found is not None:
            print(f"aud: identical up to a constant offset of {found} sample(s) "
                  f"over {min(len(sa), len(sb)) - abs(found)} compared samples")
        else:
            ok = False
            i = first_diff(a, b)
            print(f"aud: DIVERGE at byte {i} (sample {i//2}) with no constant offset <= 8")
    print("VERDICT:", "PARITY OK" if ok else "PARITY FAILED")
    return 0 if ok else 1

if __name__ == "__main__":
    sys.exit(main())
