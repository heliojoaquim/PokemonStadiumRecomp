import re, glob, subprocess
ROOT = "/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp"
GEN = ROOT + "/generated"
look = set()
for f in glob.glob(GEN + "/*.c") + [GEN + "/lookup.cpp"]:
    t = open(f, errors="ignore").read()
    for m in re.finditer(r"LOOKUP_FUNC\(0x([0-9A-Fa-f]{8})\)", t):
        look.add(m.group(1).upper())

nm = subprocess.run(["nm", "-n", ROOT + "/disasm/build/pokestadium-us.elf"],
                    capture_output=True, text=True).stdout
addr2name = {}
for line in nm.splitlines():
    p = line.split()
    if len(p) == 3 and p[1] in ("T", "t", "W", "w"):
        addr2name.setdefault(p[0].upper().zfill(8), p[2])

sl = open(ROOT + "/lib/N64ModernRuntime/N64Recomp/src/symbol_lists.cpp", errors="ignore").read()
def block(name):
    i = sl.index(name)
    j = sl.index("};", i)
    return set(re.findall(r'"([^"]+)"', sl[i:j]))
reimpl = block("N64Recomp::reimplemented_funcs")
ignored = block("N64Recomp::ignored_funcs")

inl = open(GEN + "/recomp_overlays.inl", errors="ignore").read()
inl_funcs = set(re.findall(r"\.func = ([A-Za-z_][A-Za-z0-9_]*)", inl))

cats = {"reimpl_list": [], "ignored_list": [], "other": [], "no_symbol": []}
inl_hit = 0
for a in sorted(look):
    name = addr2name.get(a)
    if name is None:
        cats["no_symbol"].append(a)
        continue
    if (name + "_recomp") in inl_funcs or name in inl_funcs:
        inl_hit += 1
    if name in reimpl:
        cats["reimpl_list"].append((a, name))
    elif name in ignored:
        cats["ignored_list"].append((a, name))
    else:
        cats["other"].append((a, name))

print("LOOKUP targets:", len(look))
for k, v in cats.items():
    print(k, len(v))
print("targets with a *_recomp/name entry in recomp_overlays.inl:", inl_hit)
for k in ("ignored_list", "other", "no_symbol"):
    print("--", k, "first 25:")
    for item in cats[k][:25]:
        print("   ", item)
