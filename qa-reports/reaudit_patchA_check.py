import re, glob, sys

GEN = "/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/generated"
files = [f for f in glob.glob(GEN + "/*.c") if not f.endswith("dispatch_aliases.c")]
wr = open(GEN + "/dispatch_aliases.c", errors="ignore").read()

pat = re.compile(
    r"RECOMP_FUNC void (static_\d+_([0-9A-Fa-f]+))\(uint8_t\* rdram, recomp_context\* ctx\) \{\s*"
    r"uint32_t recomp_prev_dispatch_entry = ctx->dispatch_entry_target;\s*"
    r"ctx->dispatch_entry_target = 0x([0-9A-Fa-f]+)u;\s*"
    r"(func_[0-9A-Fa-f]+)\(rdram, ctx\);\s*"
    r"ctx->dispatch_entry_target = recomp_prev_dispatch_entry;\s*\}")
W = pat.findall(wr)
print("total static_ wrappers in dispatch_aliases.c:", wr.count("RECOMP_FUNC void static_"))
print("wrappers matching the 7-line template:", len(W))

mismatch = [w for w in W if int(w[1], 16) != int(w[2], 16)]
print("wrappers whose entry != target literal:", len(mismatch))

mothers = {}
for name, ent, tgt, parent in W:
    mothers.setdefault(parent, set()).add(int(ent, 16))
print("distinct mother functions:", len(mothers))

# index all function definitions once
defs = {}
for f in files:
    t = open(f, errors="ignore").read()
    for m in re.finditer(r"RECOMP_FUNC void (func_[0-9A-Fa-f]+)\(uint8_t\* rdram, recomp_context\* ctx\) \{", t):
        defs[m.group(1)] = (f, t, m.end())

no_def = [p for p in mothers if p not in defs]
print("mothers without a definition:", len(no_def), no_def[:5])

missing_case = 0
missing_examples = []
mothers_with_switch = 0
for parent, entries in mothers.items():
    if parent not in defs:
        continue
    f, t, start = defs[parent]
    nxt = t.find("RECOMP_FUNC void ", start)
    body = t[start: nxt if nxt > 0 else len(t)]
    cases = set(int(x, 16) for x in re.findall(r"case 0x([0-9A-Fa-f]+)u:", body))
    if cases:
        mothers_with_switch += 1
    for e in entries:
        if e not in cases:
            missing_case += 1
            if len(missing_examples) < 5:
                missing_examples.append((parent, hex(e), f))
print("mothers whose body has a dispatch switch:", mothers_with_switch)
print("(wrapper entry, mother) pairs WITHOUT a matching case label:", missing_case)
for ex in missing_examples:
    print("  example:", ex)

# self-check replica: same regexes as verify_generated_recomp_symbols
def_re = re.compile(r"\bvoid\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(")
call_re = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*_recomp)\s*\(")
defined = set()
referenced = set()
for f in glob.glob(GEN + "/*.c"):
    c = open(f, errors="ignore").read()
    defined.update(m.group(1) for m in def_re.finditer(c))
    referenced.update(m.group(1) for m in call_re.finditer(c))
missing = sorted(n for n in referenced if n not in defined)
print("self-check replica: referenced *_recomp names:", len(referenced),
      "defined:", len(defined), "missing:", len(missing), missing[:20])
