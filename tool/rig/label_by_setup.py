"""Write a labelled copy of a run's exported CSV, with leakage_flag from the pipe setup.

usage: python -I tool/rig/label_by_setup.py <run_dir> [<run_dir> ...]

The setup comes from the run folder name: matrix_N-... (non-leak pipe) -> 0,
matrix_L-... (leak pipe) -> 1. The flag covers every row, including the
closed-valve periods. The generated <run>.csv is read, never changed; the copy
<run>_labelled.csv is byte-for-byte the same except for the last column.
"""
import re
import sys
from pathlib import Path

SETUP_FLAG = {"N": b"0", "L": b"1"}


def label(run):
    m = re.search(r"_matrix_([NL])-V\d_r\d+$", run.name)
    if not m:
        raise SystemExit(f"{run.name}: not a matrix run (expected ..._matrix_N-V#_r# or _L-)")
    flag = SETUP_FLAG[m.group(1)]
    src = run / f"{run.name}.csv"
    out = run / f"{run.name}_labelled.csv"
    lines = src.read_bytes().split(b"\r\n")
    if lines[-1] == b"":
        lines.pop()
    header, rows = lines[0], lines[1:]
    if not header.rstrip().endswith(b"leakage_flag"):
        raise SystemExit(f"{src.name}: last column is not leakage_flag")
    labelled = []
    for row in rows:
        if not row.endswith(b","):
            raise SystemExit(f"{src.name}: a row already has a leakage_flag value: {row[:40]!r}")
        labelled.append(row + flag)
    with open(out, "xb") as f:
        f.write(b"\r\n".join([header] + labelled) + b"\r\n")
    print(f"{out.name}: {len(labelled)} rows, leakage_flag={flag.decode()}")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        label(Path(arg))
