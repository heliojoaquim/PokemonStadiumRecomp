import re, glob
GEN = "/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/generated"
files = [f for f in glob.glob(GEN + "/*.c") if not f.endswith("dispatch_aliases.c")]
wr = open(GEN + "/dispatch_aliases.c", errors="ignore").read()

pat = re.compile(
    r"RECOMP_FUNC void (static_\d+_([0-9A-Fa-f]+))\(uint8_t\* rdram, recomp_context\* ctx\) \{\s*"
    r"uint32_t recomp_prev_dispatch_entry = ctx->dispatch_entry_target;\s*"
    r"ctx->dispatch_entry_target = 0x([0-9A-Fa-f]+)u;\s*"
    r"([A-Za-z_][A-Za-z0-9_]*)\(rdram, ctx\);\s*"
    r"ctx->dispatch_entry_target = recomp_prev_dispatch_entry;\s*\}")
W = pat.findall(wr)
total = wr.count("RECOMP_FUNC void static_")
print("wrappers total:", total, " parsed (any parent name):", len(W))
print("entry != target literal:", sum(1 for w in W if int(w[1], 16) != int(w[2], 16)))

mothers = {}
for name, ent, tgt, parent in W:
    mothers.setdefault(parent, set()).add(int(ent, 16))
print("distinct mothers:", len(mothers))

defs = {}
dre = re.compile(r"RECOMP_FUNC void ([A-Za-z_][A-Za-z0-9_]*)\(uint8_t\* rdram, recomp_context\* ctx\) \{")
for f in files:
    t = open(f, errors="ignore").read()
    for m in dre.finditer(t):
        defs.setdefault(m.group(1), []).append((f, t, m.end()))
dup = [k for k, v in defs.items() if len(v) > 1 and k in mothers]
print("mothers defined more than once:", len(dup), dup[:5])

no_def = [p for p in mothers if p not in defs]
print("mothers without RECOMP_FUNC definition:", len(no_def), no_def[:10])

no_switch = []
missing = []
for parent, entries in mothers.items():
    if parent not in defs:
        continue
    f, t, start = defs[parent][0]
    nxt = t.find("RECOMP_FUNC void ", start)
    body = t[start: nxt if nxt > 0 else len(t)]
    cases = set(int(x, 16) for x in re.findall(r"case 0x([0-9A-Fa-f]+)u:", body))
    if not cases:
        no_switch.append(parent)
    for e in entries:
        if e not in cases:
            missing.append((parent, hex(e), f))
print("mothers with NO dispatch switch:", len(no_switch), no_switch[:5])
print("(entry, mother) pairs without case label:", len(missing))
for m in missing[:5]:
    print("  ", m)
