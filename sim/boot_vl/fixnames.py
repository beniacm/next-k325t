#!/usr/bin/env python3
"""fixnames.py -- repair ghdl --synth output where a VHDL signal and an instance's port net get the same
Verilog name (signal ALU_Q and instance ALU's port Q -> two 'wire alu_q' in the T80N core).  ghdl then
writes 'assign X = N; // (signal)' and 'assign N = X;': the instance drives X, so the second declaration
and the '(signal)' assignment are dropped.  python3 -I fixnames.py in.v out.v"""
import re
import sys

src = open(sys.argv[1]).read().split("\n")
out = []
mod = []
def flush(mod):
    decl = {}
    drop = set()
    for i, l in enumerate(mod):
        m = re.match(r"\s*(wire|reg)\s*(\[[^\]]*\])?\s*([A-Za-z_][A-Za-z0-9_$]*);", l)
        if m:
            n = m.group(3)
            if n in decl:
                drop.add(i)
                for j, k in enumerate(mod):
                    if re.match(r"\s*assign %s = [A-Za-z_0-9$]+; // \(signal\)" % re.escape(n), k):
                        drop.add(j)
                print("fixnames: duplicate %s (lines dropped: %d)" % (n, len(drop)), file=sys.stderr)
            else:
                decl[n] = i
    return [l for i, l in enumerate(mod) if i not in drop]
for l in src:
    if l.startswith("module "):
        out += flush(mod); mod = []
    mod.append(l)
out += flush(mod)
open(sys.argv[2], "w").write("\n".join(out))
