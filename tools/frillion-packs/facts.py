"""Looks each film up on TMDB through FRAME's own catalog backend and caches the facts."""
import json, re, sys, time, urllib.parse, urllib.request, os, concurrent.futures as cf
here = os.path.dirname(os.path.abspath(__file__))
local = dict(re.findall(r"^(\w+) *= *(\S+)", open(f"{here}/../../Config/Local.xcconfig").read(), re.M))
base, key = "https://" + local["FRAME_BACKEND_HOST"], local["FRAME_BACKEND_PUBLISHABLE_KEY"]   # the app's own public client key
def get(path, **q):
    url = f"{base}/functions/v1/catalog{path}?" + urllib.parse.urlencode(q)
    return json.load(urllib.request.urlopen(urllib.request.Request(url, headers={"apikey": key}), timeout=25))
def facts(f):
    r = get("/search/movie", query=f["title"], primary_release_year=f["year"])["results"] or get("/search/movie", query=f["title"])["results"]
    best = max((x for x in r if x.get("release_date", "")[:4].isdigit() and abs(int(x["release_date"][:4]) - f["year"]) <= 1), key=lambda x: (x["title"].lower() == f["title"].lower(), x["vote_count"]))
    d = get(f"/movie/{best['id']}", append_to_response="credits")
    return f["title"], dict(id=d["id"], tmdb=d["title"], original=d["original_title"], year=int(d["release_date"][:4]), votes=d["vote_count"], poster=d["poster_path"], language=d["original_language"],
        genres=[g["name"] for g in d["genres"]], director=[c["name"] for c in d["credits"]["crew"] if c["job"] == "Director"], cast=[(c["name"], c["character"]) for c in d["credits"]["cast"][:8]])
if __name__ == "__main__":
    import films_a
    films = list(films_a.FILMS)
    try:
        import films_b; films += films_b.FILMS
    except ImportError: pass
    path = f"{here}/facts.json"; done = json.load(open(path)) if os.path.exists(path) else {}
    todo = [f for f in films if f["title"] not in done]
    with cf.ThreadPoolExecutor(4) as pool:
        for fut in [pool.submit(facts, f) for f in todo]:
            try: t, d = fut.result(); done[t] = d
            except Exception as e: print("FAILED", type(e).__name__, str(e)[:80])
    json.dump(done, open(path, "w"), indent=1, ensure_ascii=False)
    for f in todo:
        d = done.get(f["title"])
        if d: print(d["id"], f["title"], d["year"], "(!)" if d["year"] != f["year"] else "", d["director"], [c[0] + "=" + c[1][:18] for c in d["cast"][:3]], d["votes"])
