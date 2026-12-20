"""Independent Lyd Server Manager web entry point."""

import grp
import hmac
from ipaddress import IPv4Address, IPv4Network
import json
import os
from pathlib import Path
import pwd
import secrets
import subprocess
from datetime import timedelta
from threading import Lock
from time import monotonic

from flask import Flask, abort, flash, redirect, render_template, request, session, url_for
from pam import pam


app = Flask(__name__)
app.config.update(
    SECRET_KEY=secrets.token_bytes(32),
    SESSION_COOKIE_NAME="__Host-lyd-server",
    SESSION_COOKIE_SECURE=True,
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Strict",
    PERMANENT_SESSION_LIFETIME=timedelta(minutes=30),
    SESSION_REFRESH_EACH_REQUEST=False,
    MAX_CONTENT_LENGTH=16384,
)
ROOT = Path("/var/lydsrv")
MOUNTS = ROOT / "Mnt"
FOLDERS = ("Backups", "Config", "Fileshare", "Media", "Pictures", "Pods", "Storage")
FILESYSTEMS = {"ext4", "btrfs", "xfs", "vfat", "exfat"}
STORAGE = ["/usr/bin/bash", "/usr/libexec/lyd/storage-management"]
ACTIVE_SESSIONS = {}
SESSION_LOCK = Lock()
LOCAL_NETWORKS = tuple(IPv4Network(network) for network in (
    "127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
))


def local_ipv4(value):
    try:
        address = IPv4Address(value)
    except ValueError:
        return False
    return any(address in network for network in LOCAL_NETWORKS)


def signed_in_account():
    token = session.get("login")
    with SESSION_LOCK:
        record = ACTIVE_SESSIONS.get(token)
        if not record or record[1] <= monotonic():
            ACTIVE_SESSIONS.pop(token, None)
            return None
    return wheel_account(record[0])


def wheel_account(name):
    if not name or len(name) > 256 or "\0" in name:
        return None
    try:
        account = pwd.getpwnam(name)
        wheel = grp.getgrnam("wheel").gr_gid
        if account.pw_uid != 0 and wheel in os.getgrouplist(name, account.pw_gid):
            return account
    except KeyError:
        pass
    return None


def storage_admin():
    try:
        return Path("/var/lib/lyd/admin-user").read_text().strip()
    except FileNotFoundError:
        return ""


def command(arguments, *, account=None, timeout=15):
    options = {}
    if account:
        options = {
            "user": account.pw_uid,
            "group": account.pw_gid,
            "extra_groups": os.getgrouplist(account.pw_name, account.pw_gid),
            "env": {"HOME": account.pw_dir, "USER": account.pw_name, "PATH": "/usr/bin", "LC_ALL": "C"},
        }
    result = subprocess.run(arguments, capture_output=True, text=True, timeout=timeout, **options)
    if result.returncode:
        raise RuntimeError((result.stderr or result.stdout).strip() or "The command failed.")
    return result.stdout


@app.after_request
def security_headers(response):
    response.headers["Cache-Control"] = "no-store"
    response.headers["Content-Security-Policy"] = (
        "default-src 'none'; style-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"
    )
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response


@app.context_processor
def csrf_context():
    return {"csrf_token": session.setdefault("csrf", secrets.token_urlsafe(32)), "account": signed_in_account()}


@app.before_request
def protect_forms():
    # Check the socket peer, not request-supplied forwarding headers. A
    # numeric LAN Host also prevents requests through a rebound DNS name.
    if not local_ipv4(request.remote_addr):
        abort(403)
    host = request.host.partition(":")[0]
    if host != "localhost" and not local_ipv4(host):
        abort(400)
    if request.method == "POST":
        token = request.form.get("csrf", "")
        if not token.isascii() or not hmac.compare_digest(token, session.get("csrf", "")) or not token:
            abort(403)


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        name = request.form.get("username", "")
        password = request.form.get("password", "")
        account = wheel_account(name)
        if account and password and "\0" not in password and len(password) <= 1024:
            if pam().authenticate(account.pw_name, password, service="lyd-server-manager", resetcreds=False):
                token = secrets.token_urlsafe(32)
                now = monotonic()
                with SESSION_LOCK:
                    ACTIVE_SESSIONS.pop(session.get("login"), None)
                    for key, (_, expires) in list(ACTIVE_SESSIONS.items()):
                        if expires <= now:
                            del ACTIVE_SESSIONS[key]
                    if len(ACTIVE_SESSIONS) >= 256:
                        abort(503)
                    ACTIVE_SESSIONS[token] = (account.pw_name, now + app.permanent_session_lifetime.total_seconds())
                session.clear()
                session.permanent = True
                session["login"] = token
                return redirect(url_for("overview"), code=303)
        flash("Sign-in failed. Use a local administrator account.", "error")
    return render_template("login.html")


@app.post("/logout")
def logout():
    with SESSION_LOCK:
        ACTIVE_SESSIONS.pop(session.get("login"), None)
    session.clear()
    return redirect(url_for("login"), code=303)


@app.get("/")
def overview():
    account = signed_in_account()
    if not account:
        return redirect(url_for("login"))
    paths = []
    for name in (*FOLDERS, "Mnt"):
        path = ROOT / name
        try:
            target = str(path.resolve(strict=True))
        except (OSError, RuntimeError):
            target = "Missing or inaccessible"
        paths.append((path, target))
    return render_template("overview.html", paths=paths)


@app.get("/storage/setup")
def setup():
    account = signed_in_account()
    if not account:
        return redirect(url_for("login"))
    if account.pw_name != storage_admin():
        abort(403)
    try:
        disks = json.loads(command([
            "/usr/bin/lsblk", "--json", "--list", "--paths", "--output", "NAME,TYPE,SIZE,FSTYPE,UUID,MOUNTPOINTS",
        ]))["blockdevices"]
        disks = [disk for disk in disks if disk["type"] == "part" and disk["uuid"]
                 and disk["fstype"] in FILESYSTEMS and not any(disk["mountpoints"] or [])]
        mounts = json.loads(command(["/usr/bin/findmnt", "--json", "--list", "--output", "TARGET,FSTYPE"]))["filesystems"]
        mounts = [Path(mount["target"]).name for mount in mounts if Path(mount["target"]).parent == MOUNTS
                  and mount["fstype"] in FILESYSTEMS]
    except (OSError, subprocess.TimeoutExpired, RuntimeError, ValueError, KeyError):
        flash("Could not read the disk inventory.", "error")
        disks, mounts = [], []
    return render_template("storage.html", disks=disks, mounts=mounts, folders=FOLDERS)


@app.post("/storage/<operation>")
def apply_storage(operation):
    account = signed_in_account()
    if not account or account.pw_name != storage_admin():
        abort(403)
    if operation == "mount":
        args = ["setup-mount", account.pw_name, request.form.get("uuid", ""),
                request.form.get("name", ""), "yes" if "boot" in request.form else "no",
                "yes" if "writable" in request.form else "no"]
        command_account = None
    elif operation == "link":
        args = ["setup-folder", request.form.get("folder", ""), request.form.get("mount", "")]
        command_account = account
    else:
        abort(404)
    try:
        flash(command([*STORAGE, *args], account=command_account, timeout=90).strip(), "success")
    except subprocess.TimeoutExpired:
        flash("The operation timed out. Verify the mount and folder status before retrying.", "error")
    except (RuntimeError, OSError, ValueError) as error:
        flash(str(error), "error")
    return redirect(url_for("setup"), code=303)
