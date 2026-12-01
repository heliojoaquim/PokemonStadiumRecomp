import re, glob
GEN = "/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/generated"
srcs = glob.glob(GEN + "/*.c") + [GEN + "/lookup.cpp"]
look = set()
for f in srcs:
    t = open(f, errors="ignore").read()
    for m in re.finditer(r"LOOKUP_FUNC\(0x([0-9A-Fa-f]{8})\)", t):
        look.add(m.group(1).upper())
print("distinct LOOKUP_FUNC targets in generated/*.c:", len(look))

defined = set()
for f in glob.glob(GEN + "/*.c"):
    t = open(f, errors="ignore").read()
    for m in re.finditer(r"RECOMP_FUNC void (func_|static_\d+_)([0-9A-Fa-f]{8})\(", t):
        defined.add(m.group(2).upper())
inl = open(GEN + "/recomp_overlays.inl", errors="ignore").read()
inl_names = set(re.findall(r"\.func = ([A-Za-z_][A-Za-z0-9_]*)", inl))
print("entries in recomp_overlays.inl:", len(inl_names))

nodef = sorted(a for a in look if a not in defined)
print("LOOKUP targets with NO func_/static_ definition in generated:", len(nodef))
print("first 20:", nodef[:20])
