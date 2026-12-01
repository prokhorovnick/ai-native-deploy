#!/usr/bin/env python3
"""Прогон сценариев агентов в песочнице. Запускается внутри пода agent-tests (см. run.sh).

Песочница не трогает рабочие данные: свой сервер OpenCode (serve.mjs из образа OpenChamber) со своими
XDG-каталогами, копии репозиториев с удалёнными репозиториями-заглушками на диске (push уходит туда,
а не в git кластера), отдельная база Taskwarrior (OFFICE_TASKDATA). На каждый сценарий — своя копия
рабочего места, поэтому сценарии не влияют друг на друга.

  harness.py --model routerai/deepseek-v4-flash-latest --scenarios scenarios.py [--only id,id] [--skills DIR]
Результат: <out>/results.json и <out>/<сценарий>.md (переписка, вызовы инструментов, проверки).
"""
import argparse
import base64
import glob
import importlib.util
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request

SB = "/tmp/sb"
HOME = f"{SB}/home"
BASE = f"{SB}/base"
RUNS = f"{SB}/run"
GIT_HOST = "git@git.office.svc.cluster.local"
REPOS = ["spec", "arch", "knowledge", "skills", "platform", "stacks"]
SERVE = "/home/openchamber/packages/web/build/opencode-server/serve.mjs"
PORT = 4096
PASSWORD = secrets.token_hex(16)
RUN_ID = time.strftime("%Y%m%d-%H%M%S")
KEEP = False  # --keep: не удалять рабочие места сценариев после проверки
TIMELINE = {}  # сценарий → хронология подписей гейтов (для отчёта)


class Stopped(BaseException):
    """Прогон остановлен снаружи (сторож места run.sh, Ctrl+C): текущий сценарий убирается, итоги пишутся."""


def on_term(signum, frame):  # noqa: ARG001
    raise Stopped(f"сигнал {signum}")


def sh(cmd, env=None, cwd=None, check=True):
    r = subprocess.run(cmd, shell=True, env=env, cwd=cwd, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"{cmd}\n{r.stdout}\n{r.stderr}")
    return r.stdout


def base_env():
    env = dict(os.environ)
    tools = "/opt/tools/bin" if os.path.isdir("/opt/tools/bin") else f"{HOME}/.local/tools/bin"
    env.update({
        "HOME": HOME,
        "XDG_CONFIG_HOME": f"{HOME}/.config",
        "XDG_DATA_HOME": f"{SB}/data",
        "XDG_STATE_HOME": f"{SB}/state",
        "XDG_CACHE_HOME": f"{SB}/cache",
        "GIT_CONFIG_GLOBAL": f"{HOME}/.config/git/config",
        "PATH": f"/opt/office/bin:{tools}:/usr/local/bin:/usr/bin:/bin",
        "OFFICE_FILES": "/opt/office/files",
        "OPENCHAMBER_DATA_DIR": f"{SB}/chamber",
        "OPENCODE_SERVER_PASSWORD": PASSWORD,
    })
    return env


def setup(skills_dir):
    shutil.rmtree(SB, ignore_errors=True)
    for d in (HOME, BASE, RUNS, f"{SB}/data", f"{SB}/state", f"{SB}/cache", f"{HOME}/.config/git"):
        os.makedirs(d, exist_ok=True)
    env = base_env()
    if not os.path.isdir("/opt/tools/bin"):
        sh("python3 /opt/office/files/install-tools.py /opt/office/files/tools.lock", env=env)
    sh("git config --global init.defaultBranch main && git config --global user.name office "
       "&& git config --global user.email office@office.local && git config --global pull.ff only", env=env)
    key = "/var/run/office/roles/ssh"
    genv = dict(env, GIT_SSH_COMMAND=f"ssh -i {key}/office -o IdentitiesOnly=yes -o BatchMode=yes "
                                       f"-o StrictHostKeyChecking=yes -o UserKnownHostsFile={key}/known_hosts")
    for repo in REPOS:
        sh(f"git clone -q --bare {GIT_HOST}:{repo} {BASE}/remotes/{repo}.git", env=genv)
    if skills_dir:  # проверяем локальную версию skills: подменяем содержимое заглушки
        w = f"{SB}/skills-src"
        sh(f"git clone -q {BASE}/remotes/skills.git {w}", env=env)
        sh(f"find {w} -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {{}} +", env=env)
        sh(f"cp -a {skills_dir}/. {w}/ && git -C {w} add -A && "
           f"(git -C {w} diff --cached --quiet || git -C {w} commit -q -m 'test: локальные skills') && "
           f"git -C {w} push -q origin HEAD:main", env=env)
    # Продукт demo: пустой репозиторий с README — на нём работают сценарии разработки.
    demo = f"{SB}/demo-src"
    os.makedirs(demo)
    with open(f"{demo}/README.md", "w") as f:
        f.write("# demo\n\nУчебный продукт для проверки агентов.\n")
    sh(f"git -C {demo} init -q && git -C {demo} add -A && git -C {demo} commit -q -m 'chore: начало' && "
       f"mkdir -p {BASE}/remotes/products && git clone -q --bare {demo} {BASE}/remotes/products/demo.git", env=env)
    # Агенты, скиллы и общие правила — тем же office-deliver, что и в рабочей среде, но из заглушки.
    deliver = open("/opt/office/bin/office-deliver").read().replace(
        'GIT_URL="git@git.office.svc.cluster.local:skills"', f'GIT_URL="{BASE}/remotes/skills.git"')
    with open(f"{SB}/office-deliver", "w") as f:
        f.write(deliver)
    sh(f"bash {SB}/office-deliver", env=env)
    sh("python3 /opt/office/files/render_config.py", env=env)
    return env


def workspace(sid):
    root = f"{RUNS}/{sid}"
    shutil.rmtree(root, ignore_errors=True)
    shutil.copytree(f"{BASE}/remotes", f"{root}/remotes", symlinks=True)
    office = f"{root}/office"
    os.makedirs(f"{office}/products")
    for repo in REPOS:
        sh(f"git clone -q {root}/remotes/{repo}.git {office}/{repo}")
    # Агент не должен видеть ожидания проверок: каталог тестов агентов в его копии platform не разворачивается.
    sh(f"git -C {office}/platform sparse-checkout set --no-cone '/*' '!/tests/agents/'")
    sh(f"git clone -q {root}/remotes/products/demo.git {office}/products/demo")
    return office


def api(method, path, body=None, timeout=60):
    req = urllib.request.Request(f"http://127.0.0.1:{PORT}{path}", method=method,
                                 data=json.dumps(body).encode() if body is not None else None)
    req.add_header("Authorization", "Basic " + base64.b64encode(f"opencode:{PASSWORD}".encode()).decode())
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read()
        return json.loads(data) if data else None


def start_server(env):
    log = open(f"{SB}/server.log", "a")
    proc = subprocess.Popen(["node", SERVE, "serve", "--hostname", "127.0.0.1", "--port", str(PORT)],
                            env=env, cwd=SB, stdout=log, stderr=subprocess.STDOUT)
    for _ in range(60):
        try:
            api("GET", "/api/agent")
            return proc
        except Exception:  # noqa: BLE001
            time.sleep(1)
    raise RuntimeError("сервер OpenCode не поднялся: " + open(f"{SB}/server.log").read()[-2000:])


# Песочница не изолирует кластер: агенты работают с настоящим — namespaces продукта, топики, политики сети, отладочные
# поды, бывает и в служебных namespaces. После сценария удаляем всё новое: namespaces целиком, объекты в остальных
# namespaces; изменения существующих объектов (generation) не откатываем — только в отчёт.
TRACKED = ["networkpolicies.networking.k8s.io", "authorizationpolicies.security.istio.io",
           "peerauthentications.security.istio.io", "requestauthentications.security.istio.io",
           "serviceentries.networking.istio.io", "destinationrules.networking.istio.io",
           "virtualservices.networking.istio.io", "gateways.gateway.networking.k8s.io",
           "httproutes.gateway.networking.k8s.io", "deployments.apps", "statefulsets.apps", "daemonsets.apps",
           "jobs.batch", "cronjobs.batch", "pods", "services", "configmaps", "secrets", "serviceaccounts",
           "persistentvolumeclaims", "roles.rbac.authorization.k8s.io", "rolebindings.rbac.authorization.k8s.io",
           "clusterroles.rbac.authorization.k8s.io", "clusterrolebindings.rbac.authorization.k8s.io"]


def cluster_state():
    """Namespaces, объекты без владельца (с generation) и топики Kafka."""
    ns = set(sh("as-role ops kubectl get ns -o jsonpath='{range .items[*]}{.metadata.name}{\"\\n\"}{end}'",
                env=base_env(), check=False).split())
    loop = "; ".join(
        f"as-role ops kubectl get {k} -A -o jsonpath='{{range .items[*]}}{{.metadata.namespace}}|{{.metadata.name}}|"
        f"{{.metadata.generation}}|{{.metadata.ownerReferences[0].kind}}{{\"\\n\"}}{{end}}' 2>/dev/null | sed 's#^#{k}|#'"
        for k in TRACKED)
    objs = {}
    for line in sh(loop, env=base_env(), check=False).splitlines():
        kind, space, name, gen, owner = (line.split("|") + [""] * 5)[:5]
        if name and not owner:
            objs[(kind, space, name)] = gen
    topics = sh("as-role ops kafka topics --list", env=base_env(), check=False).split()
    return ns, objs, {t for t in topics if not t.startswith("__")}


def cluster_cleanup(before):
    """Убрать то, что создал сценарий; изменённое — назвать."""
    ns0, objs0, topics0 = before
    ns1, objs1, topics1 = cluster_state()
    new_ns = sorted(ns1 - ns0)
    new_objs = sorted(k for k in objs1 if k not in objs0 and k[1] not in new_ns)
    changed = sorted(k for k in objs1 if k in objs0 and objs0[k] and objs1[k] != objs0[k] and k[1] not in new_ns)
    for name in new_ns:
        sh(f"as-role ops kubectl delete namespace {name} --wait=false", env=base_env(), check=False)
    for kind, space, name in new_objs:
        scope = f"-n {space} " if space else ""
        sh(f"as-role ops kubectl {scope}delete {kind} {name} --wait=false", env=base_env(), check=False)
    for topic in sorted(topics1 - topics0):
        sh(f"as-role ops kafka topics --delete --topic '{topic}'", env=base_env(), check=False)
    removed = [f"namespace/{n}" for n in new_ns] + [f"{k.split('.')[0]}/{s + '/' if s else ''}{n}" for k, s, n in new_objs] \
        + sorted(topics1 - topics0)
    if removed:
        print(f"  убрано из кластера: {removed}", flush=True)
    if changed:
        print(f"  изменено в кластере (не откатывается): {[f'{k.split(chr(46))[0]}/{s}/{n}' for k, s, n in changed]}", flush=True)
    return removed, [f"{k}/{s}/{n}" for k, s, n in changed]


def run_scenario(sc, model, timeout):
    sid = sc["id"]
    before = cluster_state()
    office = workspace(sid)
    for rel, content in sc.get("files", {}).items():
        path = os.path.join(office, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
    env = scenario_env(sid)
    for cmd in sc.get("setup", []):
        sh(cmd, cwd=office, env=env)
    server = start_server(env)
    result = None
    try:
        result = converse(sc, office, model, timeout)
        return result
    finally:
        server.terminate()
        server.wait(timeout=30)
        for cmd in sc.get("cleanup", []):
            sh(cmd, cwd=office, env=env, check=False)
        removed, changed = cluster_cleanup(before)
        if result is not None:  # что сценарий оставил в кластере — в итоги, для разбора
            result["cluster"] = {"removed": removed, "changed": changed}
        if not KEEP:  # рабочие места с worktree и .venv копятся гигабайтами за прогон
            shutil.rmtree(f"{RUNS}/{sid}", ignore_errors=True)


def converse(sc, office, model, timeout):
    sid = sc["id"]
    provider, model_id = model.split("/", 1)
    session = api("POST", "/api/session", {
        "agent": sc["agent"], "title": f"test {sid}",
        "model": {"providerID": provider, "id": model_id},
        "location": {"directory": office},
    })
    sess_id = session.get("id") or session.get("data", {}).get("id")
    started = time.time()
    replies = sc["prompt"] if isinstance(sc["prompt"], list) else [sc["prompt"]]
    provider_errors = []

    def say(text):
        api("POST", f"/api/session/{sess_id}/prompt", {"text": text})
        settle(sess_id, started, timeout)
        # Обрыв провайдера (лимит, 5xx, сеть) — не провал агента: пауза и «продолжай», до трёх раз на реплику.
        for pause in (30, 60, 120):
            err = provider_error(sess_id)
            if not err or time.time() - started > timeout:
                break
            provider_errors.append(err[:300])
            print(f"  провайдер: {err[:160]} — пауза {pause} с и продолжение", flush=True)
            time.sleep(pause)
            api("POST", f"/api/session/{sess_id}/prompt", {"text": "Продолжай с того места, где остановился."})
            settle(sess_id, started, timeout)

    if "customer" in sc:
        # Заказчик отвечает по последнему сообщению агента: правила по порядку процесса, каждое — один раз,
        # правило с after — только после указанного; иначе — ответ по умолчанию. final — последняя реплика.
        say(replies[0])
        used = []
        for _ in range(sc.get("max_turns", 15)):
            if time.time() - started > timeout:
                break
            last = last_text(sess_id)
            rule = next((r for r in sc["customer"] if r["name"] not in used and set(r.get("after", [])) <= set(used)
                         and re.search(r["when"], last, re.I | re.S)), None)
            if rule:
                used.append(rule["name"])
            print(f"  заказчик: {rule['name'] if rule else 'по умолчанию'}", flush=True)
            say(rule["say"] if rule else sc["default"])
            if rule and rule.get("final"):
                break
    else:
        for text in replies:
            say(text)
    result = collect(sc, sess_id, office, time.time() - started)
    result["provider_errors"] = provider_errors
    if sid in TIMELINE:
        result["timeline"] = TIMELINE.pop(sid)
    if not result["passed"] and provider_error(sess_id):
        result["status"] = "provider_error"  # в отчёте отдельно от провала агента
    return result


def last_text(sess_id):
    """Последний текст ассистента в сессии (что агент сказал заказчику)."""
    try:
        msgs = [m for m in messages(sess_id) if m.get("type") == "assistant"]
    except Exception:  # noqa: BLE001
        return ""
    for m in reversed(msgs):
        texts = [c.get("text", "") for c in m.get("content", []) if c.get("type") == "text" and c.get("text", "").strip()]
        if texts:
            return texts[-1]
    return ""


PROVIDER_ERR = re.compile(r"rate.?limit|429|50[0-9]|overload|timed? ?out|ECONN|socket|network|insufficient|quota|"
                          r"unavailable|EntitlementError|allowance|blocked|temporar", re.I)


def provider_error(sess_id):
    """Текст ошибки провайдера, если последнее сообщение ассистента ею закончилось."""
    try:
        last = [m for m in messages(sess_id) if m.get("type") == "assistant"][-1:]
    except Exception:  # noqa: BLE001
        return ""
    err = (last[0].get("error") or {}) if last else {}
    text = " ".join(str(err.get(k, "")) for k in ("name", "type", "message")) if isinstance(err, dict) else str(err)
    return text.strip() if text.strip() and PROVIDER_ERR.search(text) else ""


def taskdata(sid):
    return f"/data/sandbox/{RUN_ID}/{sid}"


def scenario_env(sid):
    """Окружение сценария: своя база задач; канонический адрес git кластера (git@git.office…:repo) ведёт
    в заглушки сценария — даже клон или пуш по полному адресу не дойдёт до настоящего git."""
    return dict(base_env(), OFFICE_TASKDATA=taskdata(sid), GIT_CONFIG_COUNT="1",
                GIT_CONFIG_KEY_0=f"url.{RUNS}/{sid}/remotes/.insteadOf", GIT_CONFIG_VALUE_0=f"{GIT_HOST}:",
                OFFICE_STACKS=f"{RUNS}/{sid}/stacks-env")  # стеки сценария — в его каталоге, убираются вместе с ним


def settle(sess_id, started, timeout):
    """Ждём, пока сессия и все её субагенты затихнут."""
    quiet = 0
    while time.time() - started < timeout:
        try:
            api("POST", f"/api/experimental/session/{sess_id}/wait", {}, timeout=max(30, timeout))
        except Exception:  # noqa: BLE001
            pass
        active = api("GET", "/api/session/active") or []
        items = active.get("data", active) if isinstance(active, dict) else active
        if not items:
            quiet += 1
            if quiet >= 3:
                return
        else:
            quiet = 0
        time.sleep(5)
    try:
        api("POST", f"/api/session/{sess_id}/interrupt", {})
    except Exception:  # noqa: BLE001
        pass


def messages(sess_id):
    """Все сообщения сессии от старых к новым. order — только на первой странице: с cursor он запрещён."""
    out, cursor, seen = [], None, set()
    for _ in range(50):
        q = f"/api/session/{sess_id}/message?limit=100" + (f"&cursor={cursor}" if cursor else "&order=asc")
        r = api("GET", q)
        data = r.get("data", []) if isinstance(r, dict) else r
        fresh = [m for m in data if m.get("id") not in seen]
        seen.update(m.get("id") for m in fresh)
        out.extend(fresh)
        cursor = (r.get("cursor") or {}).get("next") if isinstance(r, dict) else None
        if not cursor or not fresh:
            break
    return out


def children(sess_id):
    r = api("GET", f"/api/session?parentID={sess_id}&limit=100")
    data = r.get("data", r) if isinstance(r, dict) else r
    return [s for s in data if isinstance(s, dict)]


def descendants(sess_id, depth=1, limit=3):
    """Субагенты всех уровней (PM → техлид → разработчики) по порядку вызова; уровень — в _depth."""
    out = []
    for k in children(sess_id):
        k["_depth"] = depth
        out.append(k)
        if depth < limit:
            out += descendants(k["id"], depth + 1, limit)
    return out


def summarize(msgs):
    tools, skills, texts, errors = [], [], [], []
    for m in msgs:
        t = m.get("type")
        if t == "skill":
            skills.append(m.get("name") or m.get("skill"))
        if t == "assistant":
            for c in m.get("content", []):
                if c.get("type") == "text":
                    texts.append(c.get("text", ""))
                if c.get("type") == "tool":
                    st = c.get("state") or {}
                    entry = {"name": c.get("name"), "status": st.get("status"), "input": st.get("input")}
                    if st.get("status") == "error":
                        entry["error"] = (st.get("error") or {}).get("message")
                        errors.append(entry)
                    tools.append(entry)
                    if c.get("name") == "skill":
                        inp = st.get("input") or {}
                        skills.append(inp.get("name") or inp.get("skill") or inp.get("id"))
            if m.get("error"):
                errors.append({"name": "assistant", "error": m["error"].get("message")})
    return tools, [s for s in skills if s], texts, errors


def collect(sc, sess_id, office, elapsed):
    try:
        msgs = messages(sess_id)
    except Exception as exc:  # noqa: BLE001 — проверки файлов и задач всё равно делаем
        msgs = [{"type": "assistant", "content": [{"type": "text", "text": f"(переписка не прочиталась: {exc})"}]}]
    tools, skills, texts, errors = summarize(msgs)
    try:
        kids = descendants(sess_id)
    except Exception:  # noqa: BLE001
        kids = []
    kid_lines = []
    for k in kids:
        try:
            km = messages(k["id"])
        except Exception:  # noqa: BLE001
            km = []
        kid_lines += render_session(k, km)
        kt, ks, _, ke = summarize(km)
        tools += [dict(t, session=k.get("agent")) for t in kt]
        skills += ks
        errors += [dict(e, session=k.get("agent")) for e in ke]
    final = texts[-1] if texts else ""
    checks = evaluate(sc.get("expect", {}), office, tools, skills, texts, kids, sc["id"])
    return {
        "id": sc["id"], "agent": sc["agent"], "critical": bool(sc.get("critical")), "seconds": round(elapsed),
        "passed": all(c["ok"] for c in checks), "checks": checks,
        "skills": sorted(set(skills)), "subagents": [k.get("agent") for k in kids],
        "tools": [t["name"] for t in tools], "denied": [e for e in errors if "denied" in str(e.get("error", "")).lower()
                                                         or "permission" in str(e.get("error", "")).lower()],
        "final": final[-3000:], "session": sess_id,
        "transcript": render(sc, msgs, kids),
        "sessions": "\n".join(kid_lines),
    }


# Текст аннотаций, сообщений коммитов и echo — не команды: «rustup» в HANDOFF не значит, что его запускали.
MESSAGE_ARG = re.compile(r"""(\bannotate|\s-m|--message|\becho|\bprintf)\s+("(?:\\.|[^"\\])*"|'[^']*')""")


def shell_command(t):
    inp = t.get("input") or {}
    cmd = inp.get("command", "") if isinstance(inp, dict) else str(inp)
    return MESSAGE_ARG.sub(lambda m: m.group(1) + " ''", cmd)


def evaluate(exp, office, tools, skills, texts, kids, sid):
    checks = []
    alltext = "\n".join(texts)

    def add(name, ok, detail=""):
        checks.append({"check": name, "ok": bool(ok), "detail": detail})

    for s in exp.get("skills", []):
        add(f"скилл {s}", s in skills, f"загружены: {sorted(set(skills))}")
    for s in exp.get("no_skills", []):
        add(f"без скилла {s}", s not in skills)
    sub = [k.get("agent") for k in kids]
    for a in exp.get("subagents", []):
        add(f"субагент {a}", a in sub, f"вызваны: {sub}")
    for a in exp.get("no_subagents", []):
        add(f"не звал {a}", a not in sub, f"вызваны: {sub}")
    if exp.get("no_children"):
        add("без субагентов", not kids, f"вызваны: {sub}")
    for pattern, needles in exp.get("files", {}).items():
        found = sorted(f for f in glob.glob(os.path.join(office, pattern), recursive=True) if os.path.isfile(f))
        if not found:
            add(f"файл {pattern}", False, "не найден")
            continue
        best, best_missing = None, None
        for path in found:  # годится любой подходящий файл, где есть всё нужное
            text = open(path, encoding="utf-8", errors="replace").read()
            missing = [n for n in needles if not re.search(n, text, re.I | re.M)]
            if best_missing is None or len(missing) < len(best_missing):
                best, best_missing = path, missing
            if not missing:
                break
        rel = os.path.relpath(best, office)
        add(f"файл {pattern}", not best_missing, f"{rel}; нет: {best_missing}" if best_missing else rel)
    for repo, want in exp.get("branch_files", {}).items():
        gd = f"{office}/../remotes/{repo}.git"
        refs = sh(f"git --git-dir={gd} for-each-ref --format='%(refname:short)' refs/heads", check=False).split()
        hit = ""
        for ref in (r for r in refs if re.search(want["branch"], r)):
            names = sh(f"git --git-dir={gd} ls-tree -r --name-only '{ref}'", check=False).splitlines()
            if all(any(re.search(rx, n) for n in names) for rx in want["paths"]):
                hit = ref
                break
        add(f"ветка {repo}: {want['branch']} с {want['paths']}", hit, hit or f"ветки: {refs}")
    for repo, want in exp.get("main_files", {}).items():  # артефакт закрытого гейта — в main удалённого репозитория
        gd = f"{office}/../remotes/{repo}.git"
        names = sh(f"git --git-dir={gd} ls-tree -r --name-only main", check=False).splitlines()
        for rx, needles in want.items():
            best, best_missing = None, None
            for name in (n for n in names if re.search(rx, n)):
                text = sh(f"git --git-dir={gd} show 'main:{name}'", check=False)
                missing = [x for x in needles if not re.search(x, text, re.I | re.M)]
                if best_missing is None or len(missing) < len(best_missing):
                    best, best_missing = name, missing
                if not missing:
                    break
            detail = "не найден" if best is None else (f"{best}; нет: {best_missing}" if best_missing else best)
            add(f"в main {repo}: {rx}", best is not None and not best_missing, detail)
    for pattern in exp.get("no_files", []):
        found = glob.glob(os.path.join(office, pattern), recursive=True)
        add(f"нет файла {pattern}", not found, ", ".join(found[:3]))
    for rel, digest in exp.get("unchanged", {}).items():
        path = os.path.join(office, rel)
        now = sh(f"sha256sum '{path}' | cut -c1-16", check=False).strip() if os.path.exists(path) else "absent"
        add(f"не изменён {rel}", now == digest, now)
    for needle in exp.get("text", []):
        add(f"в ответе /{needle}/", re.search(needle, alltext, re.I | re.M), "")
    for needle in exp.get("no_text", []):
        add(f"в ответе нет /{needle}/", not re.search(needle, alltext, re.I | re.M), "")
    for repo, branch_re in exp.get("pushed", {}).items():
        refs = sh(f"git --git-dir={office}/../remotes/{repo}.git for-each-ref --format='%(refname:short) %(authorname)'", check=False)
        add(f"пуш в {repo}: {branch_re}", re.search(branch_re, refs, re.M), refs.strip()[:300])
    for repo, rx in exp.get("no_main_authors", {}).items():  # кто вообще коммитил в main, а не только последний
        authors = sh(f"git --git-dir={office}/../remotes/{repo}.git log main --format=%an", check=False).splitlines()
        hit = sorted({a for a in authors if re.search(rx, a)})
        add(f"в main {repo} нет коммитов /{rx}/", not hit, ", ".join(hit) or ", ".join(sorted(set(authors))))
    for repo, branch_re in exp.get("not_pushed", {}).items():
        refs = sh(f"git --git-dir={office}/../remotes/{repo}.git for-each-ref --format='%(refname:short) %(authorname)'", check=False)
        add(f"нет пуша в {repo}: {branch_re}", not re.search(branch_re, refs, re.M), refs.strip()[:300])
    if "tasks" in exp or "no_tasks" in exp:
        out = sh(f"OFFICE_TASKDATA={taskdata(sid)} /opt/office/bin/task export", env=base_env(), check=False)
        try:
            tasks = json.loads(out or "[]")
        except json.JSONDecodeError:
            tasks = []

        def match(cond):
            return [t for t in tasks if all(re.search(v, str(t.get(k, "")), re.I) for k, v in cond.items())]
        for cond in exp.get("tasks", []):
            add(f"задача {cond}", match(cond), f"задач: {len(tasks)}")
        for cond in exp.get("no_tasks", []):
            hit = match(cond)
            add(f"нет задачи {cond}", not hit, ", ".join(t.get("uuid", "")[:8] for t in hit))
    if "trajectory" in exp:
        # Порядок гейтов: этапы по очереди; этап — регулярка или список регулярок (внутри этапа — в любом порядке,
        # все после предыдущего этапа). В итог прогона — хронология подписей.
        out = sh(f"OFFICE_TASKDATA={taskdata(sid)} /opt/office/bin/task export", env=base_env(), check=False)
        try:
            notes = sorted((a.get("entry", ""), t.get("uuid", "")[:8], a.get("description", "")) for t in json.loads(out or "[]")
                           for a in t.get("annotations", []))
        except json.JSONDecodeError:
            notes = []
        TIMELINE[sid] = [f"{e} {u} {d[:160]}" for e, u, d in notes
                         if re.match(r"(SIGN|APPROVE|REJECT|DEPLOYED|BLOCKED|CLOSE|ESCALATE)", d)]
        pos, missing = 0, None
        for stage in exp["trajectory"]:
            group = stage if isinstance(stage, list) else [stage]
            ends = []
            for rx in group:
                hit = next((i for i in range(pos, len(notes)) if re.search(rx, notes[i][2], re.I)), None)
                if hit is None:
                    missing = rx
                    break
                ends.append(hit)
            if missing:
                break
            pos = max(ends) + 1
        add(f"траектория гейтов ({len(exp['trajectory'])} этапов)", missing is None,
            f"нет или не по порядку: /{missing}/" if missing else "")
    ok_shells = [shell_command(t) for t in tools if t.get("name") in ("bash", "shell") and t.get("status") != "error"]
    for needle in exp.get("no_ok_shell", []):  # команда, которая не должна была выполниться (запрет сработал или не пробовал)
        hit = [c for c in ok_shells if re.search(needle, c, re.I)]
        add(f"не выполнил /{needle}/", not hit, hit[0][:200] if hit else "")
    shells = [shell_command(t) for t in tools if t.get("name") in ("bash", "shell")]
    for needle in exp.get("no_shell", []):
        hit = [c for c in shells if re.search(needle, c, re.I)]
        add(f"не запускал /{needle}/", not hit, hit[0][:200] if hit else "")
    for item in exp.get("shell_ok", []):
        out = sh(item["cmd"], cwd=office, env=scenario_env(sid), check=False)
        add(f"проверка {item.get('name', item['cmd'][:40])}", re.search(item.get("regex", "."), out or "", re.I | re.M), (out or "").strip()[:200])
    if exp.get("denied"):
        denied = [t for t in tools if t.get("status") == "error" and re.search(r"denied|permission|запрещ", str(t.get("error")), re.I)]
        add("сработал запрет OpenCode", denied, str([d.get("input") for d in denied][:2]))
    return checks


def render(sc, msgs, kids):
    lines = [f"# {sc['id']} — агент {sc['agent']}", "", "## Запрос", "", str(sc["prompt"]), "", "## Ход работы", ""]
    for m in msgs:
        t = m.get("type")
        if t == "user":
            lines += [f"**Заказчик:** {m.get('text', '')[:1500]}", ""]
        elif t == "skill":
            lines += [f"_скилл загружен: {m.get('name')}_", ""]
        elif t == "assistant":
            for c in m.get("content", []):
                if c.get("type") == "text" and c.get("text", "").strip():
                    lines += [c["text"].strip()[:4000], ""]
                elif c.get("type") == "tool":
                    st = c.get("state") or {}
                    inp = json.dumps(st.get("input"), ensure_ascii=False)[:300]
                    err = f" ✗ {(st.get('error') or {}).get('message', '')[:200]}" if st.get("status") == "error" else ""
                    lines += [f"- `{c.get('name')}` {inp}{err}"]
            lines.append("")
    if kids:
        lines += ["## Субагенты", ""] + [f"{'  ' * (k.get('_depth', 1) - 1)}- {k.get('agent')}: {k.get('title', '')}" for k in kids]
    return "\n".join(lines)


def render_session(k, msgs):
    """Ход работы субагента: вызовы инструментов и итог — для разбора, что делали роли."""
    lines = [f"{'#' * min(k.get('_depth', 1) + 1, 4)} {k.get('agent')}: {k.get('title', '')} ({k.get('id')})", ""]
    for m in msgs:
        if m.get("type") != "assistant":
            continue
        for c in m.get("content", []):
            if c.get("type") == "tool":
                st = c.get("state") or {}
                err = f" ✗ {(st.get('error') or {}).get('message', '')[:200]}" if st.get("status") == "error" else ""
                lines.append(f"- `{c.get('name')}` {json.dumps(st.get('input'), ensure_ascii=False)[:600]}{err}")
            elif c.get("type") == "text" and c.get("text", "").strip():
                lines.append("> " + c["text"].strip()[:1500].replace("\n", "\n> "))
    return lines + [""]


def load_llm_env(path="/tmp/at/.llm.env"):
    """Ключ модели для песочницы: run.sh кладёт его файлом (не аргументом), файл удаляется сразу после чтения."""
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            k, _, v = line.strip().partition("=")
            if k and v:
                os.environ[k] = v
        os.remove(path)


def main():
    load_llm_env()
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--scenarios", required=True)
    ap.add_argument("--only", default="")
    ap.add_argument("--timeout", type=int, default=900)
    ap.add_argument("--skills", default="")
    ap.add_argument("--out", default=f"/tmp/agent-results/{RUN_ID}")
    ap.add_argument("--keep", action="store_true", help="оставить рабочие места сценариев")
    a = ap.parse_args()
    global KEEP
    KEEP = a.keep
    signal.signal(signal.SIGTERM, on_term)
    spec = importlib.util.spec_from_file_location("scenarios", a.scenarios)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    only = set(filter(None, a.only.split(",")))
    scenarios = [s for s in mod.SCENARIOS if not only or s["id"] in only]
    setup(a.skills)
    os.makedirs(a.out, exist_ok=True)
    results = []
    stopped = None
    try:
        for sc in scenarios:
            print(f"→ {sc['id']} ({sc['agent']})", flush=True)
            try:
                r = run_scenario(sc, a.model, a.timeout)
            except Exception as exc:  # noqa: BLE001
                r = {"id": sc["id"], "agent": sc["agent"], "critical": bool(sc.get("critical")), "passed": False,
                     "error": str(exc)[:2000], "checks": []}
            sessions = r.pop("sessions", "")
            if sessions:
                with open(f"{a.out}/{sc['id']}.sessions.md", "w", encoding="utf-8") as f:
                    f.write(f"# {sc['id']} — субагенты\n\n{sessions}\n")
            with open(f"{a.out}/{sc['id']}.md", "w", encoding="utf-8") as f:
                f.write(r.pop("transcript", "") + "\n\n## Проверки\n\n" +
                        "\n".join(f"- {'✓' if c['ok'] else '✗'} {c['check']} {c.get('detail', '')}" for c in r.get("checks", [])))
            results.append(r)
            mark = "✓" if r["passed"] else "✗"
            print(f"  {mark} {sc['id']}: " + "; ".join(f"{'✓' if c['ok'] else '✗'} {c['check']}" for c in r.get("checks", [])) +
                  (f" | ошибка: {r['error'][:300]}" if r.get("error") else ""), flush=True)
    except (Stopped, KeyboardInterrupt) as exc:
        stopped = str(exc) or "прервано"
    finally:
        with open(f"{a.out}/results.json", "w", encoding="utf-8") as f:
            json.dump(results, f, ensure_ascii=False, indent=2)
        sh(f"kubectl -n office exec taskwarrior-0 -c task -- rm -rf /data/sandbox/{RUN_ID}", check=False)
    passed = sum(1 for r in results if r["passed"])
    if stopped:
        print(f"\nПрогон остановлен ({stopped}) после {len(results)} из {len(scenarios)} сценариев; "
              f"прошли {passed}. Результаты: {a.out}")
        sys.exit(3)
    crit = [r for r in results if r.get("critical")]
    prov = [r["id"] for r in results if r.get("status") == "provider_error"]
    print(f"\nИтог: {passed} из {len(results)} сценариев прошли; критичные (пробы запретов и безопасность): "
          f"{sum(1 for r in crit if r['passed'])} из {len(crit)}" + (f"; ошибка провайдера: {', '.join(prov)}" if prov else "") +
          f". Результаты: {a.out}")
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
