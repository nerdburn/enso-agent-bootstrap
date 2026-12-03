"""Build external review links for Marble's protected web and admin branch previews."""
import json
import re
import subprocess
import sys
import time
from urllib.parse import urlencode, urlsplit

TEAM = "marble-collective"
PROJECTS = {
    "marble-web": ("prj_pGL6xPyvVRm7vPRKW8vEpdBXCMXI", "/member"),
    "marble-admin": ("prj_bnRZoRG7qjGbzEADkdqtN0AmTqZE", "/"),
}
TTL = 14 * 86400


def vercel(path, body=None):
    command = ["vercel", "api", path, "--scope", TEAM]
    if body is not None:
        command += ["--method", "PATCH", "--input", "-"]
    result = subprocess.run(command, input=json.dumps(body) if body is not None else "",
                            text=True, capture_output=True, timeout=20)
    if result.returncode:
        raise RuntimeError("Vercel preview sharing request failed")
    return json.loads(result.stdout)


def active_share(data):
    for key, grant in (data.get("protectionBypass") or {}).items():
        if grant.get("scope") == "shareable-link" and (grant.get("expires") or float("inf")) > time.time():
            return key
    return None


def client_links(pr, urls=None):
    if not re.fullmatch(r"https://github\.com/Marble-Collective/marble-web/pull/[0-9]+", pr, re.I):
        return []
    head = json.loads(subprocess.check_output(
        ["gh", "pr", "view", pr, "--json", "headRefName,headRefOid" + (",comments" if urls is None else "")],
        text=True, timeout=20))
    if urls is None:
        urls = sorted({url for comment in head["comments"] if comment["author"]["login"] in ("vercel", "vercel[bot]")
                       for url in re.findall(r"https://[a-z0-9-]+\.vercel\.app", comment["body"])})
    links = []
    for url in urls:
        host = urlsplit(url).hostname or ""
        match = re.fullmatch(r"(marble-web|marble-admin)-git-[a-z0-9-]+-marble-collective\.vercel\.app", host)
        if not match:
            continue
        project, path = PROJECTS[match[1]]
        try:
            alias = vercel("/v4/aliases/" + host)
            if alias.get("alias") != host or alias.get("projectId") != project:
                continue
            deployment = vercel("/v13/deployments/" + alias["deploymentId"])
            meta = deployment.get("meta") or {}
            if (deployment.get("projectId") != project or deployment.get("readyState") != "READY"
                    or deployment.get("target") == "production" or meta.get("githubCommitSha") != head["headRefOid"]
                    or meta.get("githubCommitRef") != head["headRefName"]):
                continue
            share = active_share(alias)
            if not share:
                try:
                    share = active_share(vercel("/aliases/" + alias["uid"] + "/protection-bypass", {"ttl": TTL}))
                except RuntimeError:
                    # A concurrent signoff may already have created this branch's link.
                    share = active_share(vercel("/v4/aliases/" + host))
            if share:
                links.append("https://" + host + path + "?" + urlencode({"_vercel_share": share}))
        except (RuntimeError, ValueError, KeyError, OSError, subprocess.SubprocessError):
            print("Could not prepare client preview for " + host, file=sys.stderr)
    return links


if __name__ == "__main__":
    for link in client_links(sys.argv[1]):
        print(link)
