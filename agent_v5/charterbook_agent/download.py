"""Downloads the official list files into a new dated folder and records
each file's source, publication date and SHA-256 in manifest.json."""
import hashlib
import html
import http.client
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request

from . import parse, sources

UA = "Charterbook-screening-agent/1 (testnet demonstration)"


def _get(url, timeout=180, tries=4):
    """Official sites drop connections now and then: retry with a pause."""
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read(), r.geturl()
        except (OSError, urllib.error.URLError, http.client.HTTPException):
            if i == tries - 1:
                raise
            time.sleep(5 * (i + 1))


def _uae_link(page_url, link_text):
    body, final = _get(page_url)
    h = body.decode("utf-8", "replace")
    for m in re.finditer(r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>', h, re.S):
        text = html.unescape(re.sub(r"<[^>]+>", "", m.group(2))).replace("\xa0", " ").strip()
        if text == link_text and "DownloadFile" in m.group(1):
            return urllib.parse.urljoin(final, html.unescape(m.group(1)))
    raise RuntimeError("UAE list link not found on " + page_url)


def public_source(url):
    """The source as recorded in the manifest: never with a query token."""
    return url.split("?", 1)[0]


def check_count(code, entries, names=None):
    """Refuse a list that parsed to fewer entries, or fewer names, than its
    floor (review I6; review 2, m6). `names` may be the parsed entries."""
    floor = sources.MIN_ENTRIES[code]
    if entries < floor:
        raise RuntimeError("%s parsed to %d entries, fewer than %d: the file's format may have changed; "
                           "nothing is screened or posted" % (code, entries, floor))
    if names is None:
        raise RuntimeError("%s: the name count is needed for the floor check" % code)
    n = names if isinstance(names, int) else sum(len(e.names) for e in names)
    if n < sources.MIN_NAMES[code]:
        raise RuntimeError("%s parsed to %d names, fewer than %d: an alias element may have changed; "
                           "nothing is screened or posted" % (code, n, sources.MIN_NAMES[code]))


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download_all(base_dir, codes=None):
    stamp = time.strftime("%Y%m%d_%H%M%S", time.gmtime())
    out = os.path.join(base_dir, stamp)
    os.makedirs(out, mode=0o700, exist_ok=False)
    manifest = {"downloaded_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "lists": []}
    for l in sources.LISTS:
        if codes and l["code"] not in codes:
            continue
        url = l.get("url") or _uae_link(l["page"], l["link_text"])
        body, final = _get(url)
        path = os.path.join(out, l["file"])
        with open(path, "wb") as f:
            f.write(body)
        published, entries = parse.parse(l["code"], l["parser"], path)
        check_count(l["code"], len(entries), entries)
        if not published:
            raise RuntimeError(l["code"] + ": no publication date found in the file")
        manifest["lists"].append({
            "code": l["code"], "name": l["name"], "source": public_source(url),
            "file": l["file"], "published": published, "sha256": sha256_file(path),
            "bytes": len(body), "entries": len(entries), "names": sum(len(e.names) for e in entries),
        })
        print("%-8s %s  %s  %d entries" % (l["code"], published, manifest["lists"][-1]["sha256"], len(entries)))
    with open(os.path.join(out, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    return out
