import json
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
web_origin = json.loads(sys.argv[2])
clients = list(root.glob("**/index.html"))
clients = [
    p.parent
    for p in clients
    if (p.parent / "assets").is_dir()
    and (p.parent / "manifest.webmanifest").is_file()
    and "T3 Code" in (p.parent / "manifest.webmanifest").read_text()
]
assert len(clients) == 1, clients
client = clients[0]
routers = 0
pairing_redirects = 0
for path in (client / "assets").glob("*.js"):
    source = path.read_text()
    source, count = re.subn(
        r"(routeTree:[\w$]+,history:[\w$]+\([\w$]+\),context:\{\},)",
        r'\1basepath:"/t3",',
        source,
    )
    routers += count
    source, count = re.subn(
        r"(?P<prefix>\(\)=>\{(?P<router>[A-Za-z_$][\w$]*)\.history\.replace\()"
        r"(?P<quote>[`\"\'])/(?P=quote)"
        r"(?P<suffix>\),(?P=router)\.history\.flush\(\),window\.location\.reload\(\)\})",
        lambda match: match["prefix"] + '"/t3/"' + match["suffix"],
        source,
    )
    pairing_redirects += count
    source = re.sub(r"([`\"\'])/assets/", r"\1/t3/assets/", source)
    source = re.sub(r"([`\"\'])assets/", r"\1t3/assets/", source)
    path.write_text(source)
assert routers == 1, routers
assert pairing_redirects == 1, pairing_redirects
index = client / "index.html"
index.write_text(re.sub(r'((?:src|href)=")/(?!/)', r"\1/t3/", index.read_text()))
for path in (client / "assets").glob("*.css"):
    path.write_text(path.read_text().replace("url(/assets/", "url(/t3/assets/"))
manifest = client / "manifest.webmanifest"
data = json.loads(manifest.read_text())
for key in ("id", "start_url", "scope"):
    data[key] = "/t3/"
for icon in data.get("icons", []):
    icon["src"] = "/t3/" + icon["src"].lstrip("/")
manifest.write_text(json.dumps(data))

thread_link = re.compile(
    r"(?P<prefix>threadLinkFor=\([\w$]+,[\w$]+,[\w$]+\)=>\{let (?P<base>[\w$]+)=[\w$]+\.client\?"
    r"\.hostedAppUrl,[\w$]+=\{environmentId:[\w$]+\.environmentId,threadId:[\w$]+\};"
    r"return (?P=base)===void 0\?[\w$]+\([\w$]+,[\w$]+\):)"
    r"(?P<hosted>[\w$]+)\((?P<ref>[\w$]+),(?P=base)\)"
)
thread_link_replacements = 0
for path in (root / "apps/server/dist").glob("*.mjs"):
    source = path.read_text()
    if not thread_link.search(source):
        continue
    if web_origin is not None:
        source, count = thread_link.subn(
            lambda match: match["prefix"]
            + f"{json.dumps(web_origin + '/t3')}+new URL("
            + f"{match['hosted']}({match['ref']},{json.dumps(web_origin)})).pathname",
            source,
        )
        thread_link_replacements += count
    path.write_text(source)
assert web_origin is None or thread_link_replacements == 1, thread_link_replacements
