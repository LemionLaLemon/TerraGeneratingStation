#!/usr/bin/env python3
"""Upload every file in a local folder to a folder on the InterAtom FTP host, then check the sizes.

    ftp_upload.py <local dir> <remote dir under the login root> [--dry-run]

The login is read from the saved FileZilla profile "Interatom Website" (~/.config/filezilla/sitemanager.xml) inside this
script and is never printed or written anywhere. Adds and overwrites files, never deletes (so a placeholder such as
default.php that the host put there stays). Tries explicit TLS first and says so if it has to fall back to plain FTP.
"""
import base64, ftplib, os, sys, xml.etree.ElementTree as ET

PROFILE = os.environ.get("TERRA_FTP_PROFILE", "Interatom Website")


def login():
    path = os.path.expanduser("~/.config/filezilla/sitemanager.xml")
    for s in ET.parse(path).getroot().iter("Server"):
        if (s.findtext("Name") or "").strip() != PROFILE:
            continue
        host, port = s.findtext("Host"), int(s.findtext("Port") or 21)
        user = s.findtext("User")
        p = s.find("Pass")
        pw = base64.b64decode(p.text).decode() if p is not None and p.get("encoding") == "base64" else (p.text if p is not None else "")
        try:
            f = ftplib.FTP_TLS(timeout=60)
            f.connect(host, port); f.login(user, pw); f.prot_p()
            print("ftp: connected with TLS")
        except Exception as e:
            print("ftp: TLS not available (%s), using plain FTP like the saved profile" % type(e).__name__)
            f = ftplib.FTP(timeout=60)
            f.connect(host, port); f.login(user, pw)
        return f
    sys.exit("FileZilla profile %r not found" % PROFILE)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    dry = "--dry-run" in sys.argv
    if len(args) != 2:
        sys.exit(__doc__)
    local, remote = args[0], args[1].strip("/")
    files = sorted(n for n in os.listdir(local) if os.path.isfile(os.path.join(local, n)))
    if not files:
        sys.exit("nothing to upload in %s" % local)
    f = login()
    try:
        f.cwd(remote)
    except ftplib.error_perm:
        if dry:
            print("remote folder %s does not exist yet (it would be created)" % remote)
            f.quit(); return
        f.mkd(remote); f.cwd(remote)
    there = {}
    try:
        for name, facts in f.mlsd(facts=["size"]):
            there[name] = int(facts.get("size", -1))
    except ftplib.all_errors:
        pass
    total = sum(os.path.getsize(os.path.join(local, n)) for n in files)
    print("%s %d files, %.1f MB -> /%s (already there: %s)" % ("would upload" if dry else "uploading", len(files), total / 1e6, remote, ", ".join(sorted(there)) or "nothing"))
    if dry:
        f.quit(); return
    bad = 0
    for n in files:
        p = os.path.join(local, n)
        with open(p, "rb") as fh:
            f.storbinary("STOR " + n, fh)
        f.voidcmd("TYPE I")
        remote_size = f.size(n)
        ok = remote_size == os.path.getsize(p)
        bad += not ok
        print("  %-40s %9.1f KB  %s" % (n, os.path.getsize(p) / 1e3, "ok" if ok else "SIZE MISMATCH (%s)" % remote_size))
    f.quit()
    if bad:
        sys.exit("%d file(s) did not upload correctly" % bad)
    print("upload verified")


main()
