"""Fills credits into the clues from facts.json, checks who's named, and writes FrillionPacks.json."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__)); import films_a, films_b
facts = json.load(open(f"{here}/facts.json")); packs, bad = [], 0
GENRE = {"Science Fiction": "scienceFiction", "TV Movie": "tvMovie"}
for f in films_a.FILMS + films_b.FILMS:
    d = facts[f["title"]]
    names = lambda l: l[0] if len(l) == 1 else ", ".join(l[:-1]) + " and " + l[-1]
    sub = {"D": names(d["director"]), "Y": str(d["year"]), **{f"A{i+1}": c[0] for i, c in enumerate(d["cast"])}}
    fill = lambda t: re.sub(r"\{(\w+)\}", lambda m: sub[m[1]], t)
    if abs(d["year"] - f["year"]) > 1: print("YEAR?", f["title"], d["year"]); bad += 1
    # A name said to play a named part must have that part in TMDB's credits.
    for n, part in re.findall(r"\{A(\d)\}(?: is| plays| voices| as|, with)? (?:is |plays |voices |as )?(?:the |a )?(?:[a-z]+ )*([A-Z][\w.'’]+(?: [A-Z][\w'’]+)*)", f["clues"][4]):
        who, character = d["cast"][int(n) - 1]
        if not any(w.lower().strip(".") in character.lower() for w in part.split()): print("ROLE?", f["title"], "|", who, "=", character, "| clue says", part)
    votes = d["votes"]
    aliases = list(dict.fromkeys(f["aliases"] + [n for n in (d["tmdb"], d["original"]) if n != f["title"] and re.search(r"[A-Za-z]", n)]))
    packs.append(dict(id=d["id"], title=f["title"], year=d["year"], aliases=aliases, clues=[fill(c) for c in f["clues"]], hints=f["hints"], director=d["director"], cast=[c[0] for c in d["cast"][:5]],
        genres=[GENRE.get(g, g.lower()) for g in d["genres"]], language=d["language"], series=f["series"], reach=3 if votes >= 14000 else 2 if votes >= 4000 else 1, poster=d["poster"]))
assert len({p["id"] for p in packs}) == len(packs), "duplicate ids"
json.dump(dict(version=1, packs=packs), open(f"{here}/../../FRAME/Frillion/Resources/FrillionPacks.json", "w"), ensure_ascii=False, indent=1)
from collections import Counter
print(len(packs), "packs", Counter(p["reach"] for p in packs), Counter(p["language"] for p in packs), "problems", bad)
if "-v" in sys.argv:   # LAST clue of each, to read against the cast list
    for p in packs: print(p["title"], "|", p["clues"][3], "|", p["clues"][4])
