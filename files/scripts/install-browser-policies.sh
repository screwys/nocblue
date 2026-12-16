#!/usr/bin/env bash
set -euo pipefail

install -D -m 0644 \
    /usr/share/nocblue/browser-policies/firefox.json \
    /usr/lib64/firefox/distribution/policies.json

# New Firefox profiles start from arkenfox, as default prefs the user can still change.
# The zz- name loads it after Fedora's defaults.
arkenfox_version=144.0
arkenfox="$(mktemp)"
curl -fsSL --retry 3 -o "${arkenfox}" \
    "https://raw.githubusercontent.com/arkenfox/user.js/${arkenfox_version}/user.js"
printf '%s  %s\n' \
    e4ab33c6914899175cf7035e0e57a2d7f08ac887d8f957f1199e7e49bbe7e33e \
    "${arkenfox}" | sha256sum -c -
{
    sed 's/^user_pref(/pref(/' "${arkenfox}"
    printf '\n// nocblue: private windows keep the policy default engine, DuckDuckGo.\n'
    printf 'pref("browser.search.separatePrivateDefault", false);\n'
} >/usr/lib64/firefox/browser/defaults/preferences/zz-arkenfox.js
rm -f "${arkenfox}"

python3 - <<'PY'
import json
from pathlib import Path

targets = (
    Path("/usr/share/librewolf/distribution/policies.json"),
    Path("/usr/lib64/librewolf/distribution/policies.json"),
    Path("/usr/lib/librewolf/distribution/policies.json"),
)
extra_path = Path("/usr/share/nocblue/browser-policies/librewolf-extension-settings.json")

data = {"policies": {}}
for target in targets:
    if target.exists():
        data = json.loads(target.read_text(encoding="utf-8"))
        break

extra = json.loads(extra_path.read_text(encoding="utf-8"))
policies = data.setdefault("policies", {})

for key, value in extra["policies"].items():
    if isinstance(value, dict) and isinstance(policies.get(key), dict):
        policies[key].update(value)
    else:
        policies[key] = value

for target in targets:
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(data, indent=4) + "\n", encoding="utf-8")
PY

rm -f \
    /etc/trivalent/policies/managed/nocblue-search.json \
    /etc/trivalent/policies/managed/nocblue-extensions.json

install -D -m 0644 \
    /usr/share/nocblue/browser-policies/trivalent-duckduckgo.json \
    /etc/trivalent/policies/recommended/nocblue-search.json

install -D -m 0644 \
    /usr/share/nocblue/browser-policies/trivalent-extensions.json \
    /etc/trivalent/policies/recommended/nocblue-extensions.json

install_chromium_policy() {
    local target_dir="$1"
    install -D -m 0644 \
        /usr/share/nocblue/browser-policies/chromium-extensions.json \
        "${target_dir}/nocblue-extensions.json"
}

install_chromium_startup_defaults() {
    local target_dir="$1"
    install -D -m 0644 \
        /usr/share/nocblue/browser-policies/chromium-startup-defaults.json \
        "${target_dir}/nocblue-startup-defaults.json"
}

install_chromium_policy /etc/brave/policies/managed
install_chromium_policy /etc/chromium/policies/managed
install_chromium_policy /etc/helium/policies/managed
install_chromium_startup_defaults /etc/brave/policies/recommended
install_chromium_startup_defaults /etc/chromium/policies/recommended
install_chromium_startup_defaults /etc/helium/policies/recommended

python3 - <<'PY'
import json
from pathlib import Path

target = Path("/etc/trivalent/master_preferences")
extra_path = Path("/usr/share/nocblue/browser-policies/trivalent-master-preferences.json")

try:
    data = json.loads(target.read_text(encoding="utf-8")) if target.exists() else {}
except Exception:
    data = {}

extra = json.loads(extra_path.read_text(encoding="utf-8"))

def deep_merge(dst, src):
    for key, value in src.items():
        if isinstance(value, dict) and isinstance(dst.get(key), dict):
            deep_merge(dst[key], value)
        else:
            dst[key] = value

deep_merge(data, extra)
target.parent.mkdir(parents=True, exist_ok=True)
target.write_text(json.dumps(data, indent=4) + "\n", encoding="utf-8")
PY

install -d -m 0755 /etc/trivalent/trivalent.conf.d
cat > /etc/trivalent/trivalent.conf.d/20-nocblue.conf <<'EOF'
CHROMIUM_FLAGS+=" --gtk-version=4"
EOF

add_gtk_flag_to_desktop() {
    local desktop_file="$1"
    [[ -f "${desktop_file}" ]] || return 0

    python3 - "${desktop_file}" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
changed = False
out = []

for line in lines:
    if line.startswith("Exec=") and "--gtk-version=" not in line:
        command = line[len("Exec="):]
        binary, sep, rest = command.partition(" ")
        line = f"Exec={binary} --gtk-version=4"
        if sep:
            line = f"{line} {rest}"
        changed = True
    out.append(line)

if changed:
    path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
}

remove_mime_associations() {
    local desktop_file="$1"
    [[ -f "${desktop_file}" ]] || return 0

    python3 - "${desktop_file}" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
out = [line for line in lines if not line.startswith("MimeType=")]

if out != lines:
    path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY
}

add_gtk_flag_to_desktop /usr/share/applications/brave-origin-beta.desktop
add_gtk_flag_to_desktop /usr/share/applications/com.brave.Origin.beta.desktop
add_gtk_flag_to_desktop /usr/share/applications/helium.desktop
add_gtk_flag_to_desktop /usr/share/applications/chromium-browser.desktop
remove_mime_associations /usr/share/applications/com.brave.Origin.beta.desktop
