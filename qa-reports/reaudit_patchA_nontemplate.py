import re
GEN = "/home/helio_coelho/stadiumPS4/PokemonStadiumRecomp/generated"
wr = open(GEN + "/dispatch_aliases.c", errors="ignore").read()
blocks = re.split(r"(?=RECOMP_FUNC void static_)", wr)
blocks = [b for b in blocks if b.startswith("RECOMP_FUNC void static_")]
tpl = re.compile(
    r"^RECOMP_FUNC void static_\d+_[0-9A-Fa-f]+\(uint8_t\* rdram, recomp_context\* ctx\) \{\s*"
    r"uint32_t recomp_prev_dispatch_entry = ctx->dispatch_entry_target;\s*"
    r"ctx->dispatch_entry_target = 0x[0-9A-Fa-f]+u;\s*func_[0-9A-Fa-f]+\(rdram, ctx\);\s*"
    r"ctx->dispatch_entry_target = recomp_prev_dispatch_entry;\s*\}", re.S)
odd = [b for b in blocks if not tpl.match(b)]
print("blocks:", len(blocks), "non-template:", len(odd))
kinds = {}
for b in odd:
    head = b.split("\n")[0]
    key = re.sub(r"[0-9A-Fa-f]{8}", "X", re.sub(r"static_\d+_", "static_S_", head))
    kinds[key] = kinds.get(key, 0) + 1
for k, v in sorted(kinds.items(), key=lambda x: -x[1])[:10]:
    print(v, k)
if odd:
    print("--- sample non-template block:")
    print(odd[0][:700])
    print("--- sample 2:")
    print(odd[-1][:700])
