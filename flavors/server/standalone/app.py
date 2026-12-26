"""Independent Lyd Server Manager web entry point."""

from datetime import timedelta
import grp
import hmac
from ipaddress import IPv4Address, IPv4Network
import json
import os
from pathlib import Path
import pwd
import re
import secrets
import socket
import subprocess
from threading import Lock
from time import monotonic

from flask import Flask, abort, flash, g, redirect, render_template, request, session, url_for
from pam import pam
import yaml


app = Flask(__name__)
app.config.update(
    SECRET_KEY=secrets.token_bytes(32),
    SESSION_COOKIE_NAME="__Host-lyd-server",
    SESSION_COOKIE_SECURE=True,
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Strict",
    PERMANENT_SESSION_LIFETIME=timedelta(minutes=30),
    SESSION_REFRESH_EACH_REQUEST=False,
    MAX_CONTENT_LENGTH=256 * 1024,
)
ROOT = Path("/var/lydsrv")
MOUNTS = ROOT / "Mnt"
FOLDERS = ("Backups", "Config", "Fileshare", "Media", "Pictures", "Pods", "Storage")
FILESYSTEMS = {"ext4", "btrfs", "xfs", "vfat", "exfat"}
STORAGE = ["/usr/bin/bash", "/usr/libexec/lyd/storage-management"]
COMPOSE = "/usr/libexec/lyd/compose-projects"
COMMAND_ERRORS = (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired)
CASAOS_CACHE = {"until": 0.0, "data": None}
CASAOS_LOCK = Lock()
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


def command(arguments, *, account=None, timeout=15, stdin=None, user_manager=False):
    options = {}
    if account:
        runtime = f"/run/user/{account.pw_uid}"
        options = {
            "user": account.pw_uid,
            "group": account.pw_gid,
            "extra_groups": os.getgrouplist(account.pw_name, account.pw_gid),
            "env": {
                "HOME": account.pw_dir, "USER": account.pw_name, "PATH": "/usr/bin", "LC_ALL": "C",
                "XDG_RUNTIME_DIR": runtime,
            },
        }
        if user_manager:
            if not Path(runtime, "bus").is_socket():
                raise RuntimeError("The rootless user service is unavailable. Run lyd setup server as this user to keep it available.")
            # The system user manager starts Podman outside the web service's
            # NoNewPrivileges sandbox, so its rootless UID mapping still works.
            arguments = [
                "/usr/bin/systemd-run", "--user", "--quiet", "--pipe", "--wait", "--collect",
                f"--property=RuntimeMaxSec={timeout - 5}s", "--", *arguments,
            ]
    result = subprocess.run(arguments, input=stdin, capture_output=True, text=True, timeout=timeout, **options)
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
    account = g.account
    return {"csrf_token": session.setdefault("csrf", secrets.token_urlsafe(32)), "account": account,
            "can_setup_storage": bool(account and account.pw_name == storage_admin())}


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
    g.account = signed_in_account()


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
    if not g.account:
        return redirect(url_for("login"))
    uptime = float(Path("/proc/uptime").read_text().split()[0])
    memory = dict(line.split(":", 1) for line in Path("/proc/meminfo").read_text().splitlines())
    total_mib = int(memory["MemTotal"].split()[0]) // 1024
    available_mib = int(memory["MemAvailable"].split()[0]) // 1024
    return render_template("overview.html", hostname=socket.gethostname(),
                           uptime_hours=int(uptime // 3600), uptime_minutes=int(uptime // 60) % 60,
                           total_mib=total_mib, available_mib=available_mib,
                           load=" / ".join(f"{value:.2f}" for value in os.getloadavg()))


@app.get("/ports")
def ports():
    if not g.account:
        return redirect(url_for("login"))
    listeners = []
    try:
        output = command(["/usr/bin/ss", "-H", "-lntu"])
        for line in output.splitlines():
            fields = line.split()
            if len(fields) >= 5:
                listeners.append((fields[0], fields[1], fields[4]))
    except COMMAND_ERRORS as error:
        flash(str(error), "error")
    return render_template("ports.html", listeners=listeners)


def compose(operation, data=None):
    runtime_operation = operation in ("start", "stop")
    timeout = 180 if runtime_operation else 30 if operation in ("catalog", "import-casaos") else 15
    return command([COMPOSE, operation], account=g.account, user_manager=runtime_operation,
                   timeout=timeout, stdin=json.dumps(data or {}))


def casaos_catalog(account):
    now = monotonic()
    with CASAOS_LOCK:
        if CASAOS_CACHE["data"] is not None and CASAOS_CACHE["until"] > now:
            return CASAOS_CACHE["data"]
        data = json.loads(command([COMPOSE, "catalog"], account=account, timeout=30))
        CASAOS_CACHE.update(data=data, until=now + 900)
        return data


@app.get("/catalog")
def catalog():
    if not g.account:
        return redirect(url_for("login"))
    query = request.args.get("q", "").strip()[:100].casefold()
    try:
        catalog_data = casaos_catalog(g.account)
        apps = [name for name in catalog_data["apps"] if query in name.casefold()]
        error = ""
    except COMMAND_ERRORS as exception:
        apps, catalog_data, error = [], {"revision": ""}, str(exception)
    return render_template("catalog.html", apps=apps, revision=catalog_data["revision"], query=query,
                           catalog_error=error, count=len(apps))


@app.get("/catalog/<slug>")
def catalog_detail(slug):
    if not g.account:
        return redirect(url_for("login"))
    try:
        revision = request.args.get("revision", "")
        item = json.loads(compose("import-casaos", {"slug": slug, "revision": revision}))
    except COMMAND_ERRORS as error:
        flash(str(error), "error")
        return redirect(url_for("catalog"), code=303)
    return render_template("casaos-detail.html", item=item, revision=revision)


@app.post("/catalog/import")
def import_catalog_app():
    if not g.account:
        abort(403)
    slug = request.form.get("slug", "")
    revision = request.form.get("revision", "")
    try:
        imported = json.loads(compose("import-casaos", {"slug": slug, "revision": revision}))
    except COMMAND_ERRORS as error:
        flash(str(error), "error")
        return redirect(url_for("catalog"), code=303)
    metadata = {
        "slug": imported["slug"], "title": imported["name"],
        "url": f"https://github.com/IceWhaleTech/CasaOS-AppStore/tree/{revision}/Apps/{slug}",
        "revision": revision,
    }
    fields = {"name": slugify_store_name(slug), "source": imported["source"], "env": imported["env"],
              "casaos_slug": metadata["slug"], "casaos_title": metadata["title"],
              "casaos_url": metadata["url"], "casaos_revision": metadata["revision"],
              "casaos_description": imported.get("description", ""),
              "casaos_category": imported.get("category", "")}
    return render_template("compose-editor.html", fields=fields, mode="manual", preview=imported["ports"],
                           casaos=imported, casaos_origin=metadata)


def slugify_store_name(value):
    slug = re.sub(r"[^a-z0-9_-]+", "-", value.lower()).strip("-_")[:63]
    return slug or "app"


@app.get("/containers")
def containers():
    if not g.account:
        return redirect(url_for("login"))
    try:
        items = json.loads(command(["/usr/bin/podman", "--remote=false", "ps", "-a", "--format", "json"],
                                   account=g.account, user_manager=True))
    except COMMAND_ERRORS as error:
        flash(str(error)[-1500:], "error")
        items = []
    return render_template("containers.html", containers=items)


@app.get("/compose")
def projects():
    if not g.account:
        return redirect(url_for("login"))
    try:
        names = json.loads(compose("list"))
    except COMMAND_ERRORS as error:
        flash(str(error), "error")
        names = []
    return render_template("projects.html", names=names)


def guided_yaml(fields):
    image = fields.get("image", "").strip()
    if not image:
        raise ValueError("Enter a container image before using the guided editor.")
    service = {"image": image}
    for field in ("ports", "volumes", "environment"):
        entries = [line.strip() for line in fields.get(field, "").splitlines() if line.strip()]
        if entries:
            service[field] = entries
    restart = fields.get("restart", "")
    if restart in ("always", "unless-stopped", "on-failure"):
        service["restart"] = restart
    return yaml.safe_dump({"services": {"app": service}}, sort_keys=False)


@app.route("/compose/new", methods=["GET", "POST"])
def new_project():
    if not g.account:
        return redirect(url_for("login"))
    fields = request.form.to_dict()
    mode = "manual" if fields.get("mode") == "manual" else "guided"
    preview = None
    casaos = {"name": fields.get("casaos_title", ""), "description": fields.get("casaos_description", ""),
              "category": fields.get("casaos_category", ""), "website": fields.get("casaos_website", "")}
    casaos_origin = {"slug": fields.get("casaos_slug", ""), "title": casaos["name"],
                     "url": fields.get("casaos_url", ""), "revision": fields.get("casaos_revision", "")}
    imported = bool(casaos_origin["slug"])
    if request.method == "POST":
        try:
            action = fields.get("action")
            if action == "manual":
                if not fields.get("source", "").strip():
                    fields["source"] = guided_yaml(fields) if fields.get("image", "").strip() else "services:\n"
                mode = "manual"
            elif action == "guided":
                mode = "guided"
            elif action in ("preview", "save"):
                source = fields.get("source", "") if mode == "manual" else guided_yaml(fields)
                data = {"source": source, "env": fields.get("env", ""), "name": fields.get("name", "")}
                if imported:
                    data["casaos"] = casaos_origin
                if action == "preview":
                    preview = json.loads(compose("preview", data))
                else:
                    compose("save", data)
                    flash("Project saved. Review its ports before starting it.", "success")
                    return redirect(url_for("project", name=data["name"]), code=303)
            else:
                abort(400)
        except COMMAND_ERRORS as error:
            flash(str(error), "error")
    return render_template("compose-editor.html", fields=fields, mode=mode, preview=preview,
                           casaos=casaos if imported else None, casaos_origin=casaos_origin if imported else None)


@app.get("/compose/project/<name>")
def project(name):
    if not g.account:
        return redirect(url_for("login"))
    try:
        details = json.loads(compose("show", {"name": name}))
    except COMMAND_ERRORS as error:
        flash(str(error), "error")
        return redirect(url_for("projects"))
    return render_template("project.html", name=name, ports=details["ports"], casaos=details.get("casaos"))


@app.post("/compose/project/<name>")
def run_project(name):
    if not g.account:
        abort(403)
    action = request.form.get("action")
    if action not in ("start", "stop"):
        abort(400)
    try:
        compose(action, {"name": name})
        flash(f"{'Started' if action == 'start' else 'Stopped'} {name}.", "success")
    except subprocess.TimeoutExpired:
        flash("The operation timed out. Check container status before retrying.", "error")
    except (OSError, RuntimeError, ValueError) as error:
        flash(str(error)[-1500:], "error")
    return redirect(url_for("project", name=name), code=303)


@app.get("/storage")
def storage():
    if not g.account:
        return redirect(url_for("login"))
    paths = []
    for name in (*FOLDERS, "Mnt"):
        path = ROOT / name
        try:
            target = str(path.resolve(strict=True))
        except (OSError, RuntimeError):
            target = "Missing or inaccessible"
        paths.append((path, target))
    return render_template("storage-overview.html", paths=paths)


@app.get("/storage/setup")
def setup():
    account = g.account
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
    account = g.account
    if not account or account.pw_name != storage_admin():
        abort(403)
    if operation == "mount":
        args = ["setup-mount", account.pw_name, request.form.get("uuid", ""),
                request.form.get("name", ""), "yes" if "boot" in request.form else "no",
                "yes" if "writable" in request.form else "no"]
        command_account = None
    elif operation == "link":
        folder = request.form.get("folder", "")
        if folder == "__custom__":
            folder = request.form.get("custom_name", "")
        args = ["setup-folder", folder, request.form.get("mount", ""), request.form.get("subfolder", "")]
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
