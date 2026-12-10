import json, os, re, shutil, subprocess, threading, uuid
from flask import Flask, jsonify, request, send_from_directory

app = Flask(__name__, static_folder="static")


@app.get("/")
def index():
    return send_from_directory("static", "index.html")
BASE = os.path.expanduser("~/paas")
TEMPLATE = os.path.join(BASE, "terraform")
SCRIPTS = os.path.join(BASE, "scripts")
WORK = os.path.join(BASE, "deployments")
STATE = os.path.join(BASE, "state.json")
LOCK = threading.Lock()

IP_PREFIX = "192.168.234."
IP_POOL = range(10, 51)
FRAMEWORKS = {"flask", "django", "nodejs", "laravel", "static"}

RE_NAME = re.compile(r"^[a-z0-9-]{3,30}$")
RE_BRANCH = re.compile(r"^[A-Za-z0-9._/-]{1,50}$")
RE_REPO = re.compile(r"^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")

os.makedirs(WORK, exist_ok=True)


def load():
    if not os.path.exists(STATE):
        return {}
    with open(STATE) as f:
        return json.load(f)


def save(data):
    with open(STATE, "w") as f:
        json.dump(data, f, indent=2)


def update(dep_id, **kw):
    with LOCK:
        data = load()
        if dep_id in data:
            data[dep_id].update(kw)
            save(data)


def free_ip(data):
    used = {d["ip"] for d in data.values()}
    for n in IP_POOL:
        ip = IP_PREFIX + str(n)
        if ip not in used:
            return ip
    return None


def run(dep_id, args, ok_status, fail_status):
    wd = os.path.join(WORK, dep_id)
    with open(os.path.join(wd, "terraform.log"), "a") as log:
        p = subprocess.run(["terraform"] + args, cwd=wd, stdout=log,
                           stderr=subprocess.STDOUT, env=os.environ.copy())
    update(dep_id, status=ok_status if p.returncode == 0 else fail_status)
    return p.returncode
def deploy_thread(dep_id):
    update(dep_id, status="en cours")
    ok = False
    for _ in range(3):
        if run(dep_id, ["init", "-input=false"], "en cours", "échec") == 0:
            ok = True
            break
    if not ok:
        return
    run(dep_id, ["apply", "-auto-approve", "-input=false"], "en ligne", "échec")

def destroy_thread(dep_id):
    update(dep_id, status="suppression")
    if run(dep_id, ["destroy", "-auto-approve", "-input=false"], "supprimé", "échec") == 0:
        with LOCK:
            data = load()
            data.pop(dep_id, None)
            save(data)


@app.post("/api/deploy")
def deploy():
    p = request.get_json(force=True, silent=True) or {}
    name = str(p.get("name", ""))
    framework = str(p.get("framework", ""))
    repo = str(p.get("repo_url", ""))
    branch = str(p.get("branch", "main"))

    if not RE_NAME.match(name):
        return jsonify(error="Nom invalide (a-z, 0-9, tirets, 3-30)"), 400
    if framework not in FRAMEWORKS:
        return jsonify(error="Framework inconnu"), 400
    if not RE_REPO.match(repo):
        return jsonify(error="URL invalide (https://github.com/user/projet)"), 400
    if not RE_BRANCH.match(branch):
        return jsonify(error="Branche invalide"), 400

    with LOCK:
        data = load()
        ip = free_ip(data)
        if not ip:
            return jsonify(error="Plus d'IP disponible"), 503
        dep_id = uuid.uuid4().hex[:8]
        data[dep_id] = {"id": dep_id, "name": name, "framework": framework,
                        "repo_url": repo, "branch": branch, "ip": ip,
                        "status": "en attente", "url": "http://" + ip}
        save(data)

    wd = os.path.join(WORK, dep_id)
    os.makedirs(wd)
    shutil.copy(os.path.join(TEMPLATE, "main.tf"), wd)
    os.makedirs(os.path.join(wd, "scripts"))
    for s in ("install_framework.sh", "deploy_app.sh"):
        shutil.copy(os.path.join(SCRIPTS, s), os.path.join(wd, "scripts", s))

    with open(os.path.join(wd, "terraform.tfvars.json"), "w") as f:
        json.dump({"app_name": name, "framework": framework, "repo_url": repo,
                   "branch": branch, "ip": ip}, f)

    threading.Thread(target=deploy_thread, args=(dep_id,), daemon=True).start()
    return jsonify(id=dep_id, ip=ip, status="en attente"), 202


@app.get("/api/deployments")
def list_deployments():
    return jsonify(list(load().values()))


@app.get("/api/deployments/<dep_id>")
def get_deployment(dep_id):
    d = load().get(dep_id)
    return (jsonify(d), 200) if d else (jsonify(error="introuvable"), 404)


@app.get("/api/deployments/<dep_id>/logs")
def logs(dep_id):
    path = os.path.join(WORK, dep_id, "terraform.log")
    if dep_id not in load() or not os.path.exists(path):
        return jsonify(logs=""), 404
    with open(path, errors="replace") as f:
        return jsonify(logs="".join(f.readlines()[-60:]))


@app.delete("/api/deployments/<dep_id>")
def delete(dep_id):
    if dep_id not in load():
        return jsonify(error="introuvable"), 404
    threading.Thread(target=destroy_thread, args=(dep_id,), daemon=True).start()
    return jsonify(status="suppression"), 202


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=5000)
