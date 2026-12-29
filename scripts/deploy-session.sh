#!/usr/bin/env bash
set -euo pipefail

# Deploys the locally built Kmac prefix (/home/shaque/Projects/Kmac/usr) to /opt/kmac,
# registers a side-by-side Wayland session for GDM, and provisions the isolated 'kmac'
# test user so your primary user's GNOME config remains untouched.

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: run with sudo: sudo $0" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_PREFIX="${ROOT_DIR}/usr"
DST_PREFIX="/opt/kmac"
STAGE_PREFIX="/opt/kmac.new"

if [[ ! -x "${SRC_PREFIX}/bin/startplasma-wayland" ]]; then
  echo "ERROR: missing built prefix at ${SRC_PREFIX} (run kde-builder first)" >&2
  exit 1
fi

# 1. Stage copy into /opt/kmac.new (keeps caller's home directory 0700 untouched)
rm -rf "${STAGE_PREFIX}"
mkdir -p "${STAGE_PREFIX}"
cp -a "${SRC_PREFIX}/." "${STAGE_PREFIX}/"

# Rewrite hardcoded text references from SRC_PREFIX -> DST_PREFIX
while IFS= read -r -d '' f; do
  sed -i "s|${SRC_PREFIX}|${DST_PREFIX}|g" "$f"
done < <(grep -rlIZ "${SRC_PREFIX}" "${STAGE_PREFIX}/" || true)

# Rewrite symlinks pointing into SRC_PREFIX -> DST_PREFIX
while IFS= read -r -d '' link; do
  target="$(readlink "$link")"
  new_target="${target/${SRC_PREFIX}/${DST_PREFIX}}"
  ln -sfn "$new_target" "$link"
done < <(find "${STAGE_PREFIX}" -type l -lname "*${SRC_PREFIX}*" -print0)

# Write Kmac Wayland session launcher
cat > "${STAGE_PREFIX}/bin/start-kmac-wayland" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/kmac/bin:${PATH}"
export LD_LIBRARY_PATH="/opt/kmac/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export XDG_DATA_DIRS="/opt/kmac/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export XDG_CONFIG_DIRS="/opt/kmac/etc/xdg:${XDG_CONFIG_DIRS:-/etc/xdg}"
export QT_PLUGIN_PATH="/opt/kmac/lib/plugins${QT_PLUGIN_PATH:+:${QT_PLUGIN_PATH}}"
export QML2_IMPORT_PATH="/opt/kmac/lib/qml${QML2_IMPORT_PATH:+:${QML2_IMPORT_PATH}}"
export QML_IMPORT_PATH="/opt/kmac/lib/qml${QML_IMPORT_PATH:+:${QML_IMPORT_PATH}}"
export QT_QUICK_CONTROLS_STYLE_PATH="/opt/kmac/lib/qml/QtQuick/Controls.2/${QT_QUICK_CONTROLS_STYLE_PATH:+:${QT_QUICK_CONTROLS_STYLE_PATH}}"
export KDEDIRS="/opt/kmac:/usr"
export XCURSOR_PATH="${HOME}/.local/share/icons:${HOME}/.icons:/opt/kmac/share/icons:/usr/share/icons:/usr/share/pixmaps"
export SASL_PATH="/opt/kmac/lib/sasl2:${SASL_PATH:-/usr/lib/sasl2}"
export PYTHONPATH="/opt/kmac/lib/python3.14/site-packages${PYTHONPATH:+:${PYTHONPATH}}"
export MANPATH="/opt/kmac/share/man:${MANPATH:-/usr/local/share/man:/usr/share/man}"

exec /opt/kmac/lib/libexec/plasma-dbus-run-session-if-needed /opt/kmac/bin/startplasma-wayland
LAUNCHER
chmod 0755 "${STAGE_PREFIX}/bin/start-kmac-wayland"

# Normalize ownership & permissions (world-readable/executable, root-owned)
chown -R root:root "${STAGE_PREFIX}"
chmod -R a+rX,go-w "${STAGE_PREFIX}"

# Atomic swap into /opt/kmac
rm -rf /opt/kmac.old
if [[ -d "${DST_PREFIX}" ]]; then
  mv "${DST_PREFIX}" /opt/kmac.old
fi
mv "${STAGE_PREFIX}" "${DST_PREFIX}"
rm -rf /opt/kmac.old

# 2. Register side-by-side Wayland session for GDM
cat > /usr/share/wayland-sessions/kmac.desktop <<DESKTOP
[Desktop Entry]
Type=Application
Name=Kmac (Plasma 6.8 Fork)
Comment=Isolated Kmac session built from ${ROOT_DIR}
Exec=/opt/kmac/bin/start-kmac-wayland
TryExec=/opt/kmac/bin/start-kmac-wayland
DesktopNames=KDE
DESKTOP
chmod 0644 /usr/share/wayland-sessions/kmac.desktop

# 3. Create dedicated test user 'kmac' if missing
if ! id kmac >/dev/null 2>&1; then
  useradd -m -G wheel -s /bin/bash -c "Kmac Test User" kmac
  echo "Created user 'kmac' (run 'sudo passwd kmac' to set its login password)."
fi

# 4. Configure systemd user unit overrides and environment.d ONLY for user 'kmac'
install -d -m 0755 -o kmac -g kmac /home/kmac/.config /home/kmac/.config/environment.d /home/kmac/.config/systemd /home/kmac/.config/systemd/user
cat > /home/kmac/.config/environment.d/10-kmac.conf <<'ENVCONF'
PATH=/opt/kmac/bin:/usr/local/sbin:/usr/local/bin:/usr/bin
LD_LIBRARY_PATH=/opt/kmac/lib
XDG_DATA_DIRS=/opt/kmac/share:/usr/local/share:/usr/share
XDG_CONFIG_DIRS=/opt/kmac/etc/xdg:/etc/xdg
QT_PLUGIN_PATH=/opt/kmac/lib/plugins
QML2_IMPORT_PATH=/opt/kmac/lib/qml
QML_IMPORT_PATH=/opt/kmac/lib/qml
QT_QUICK_CONTROLS_STYLE_PATH=/opt/kmac/lib/qml/QtQuick/Controls.2/
KDEDIRS=/opt/kmac:/usr
ENVCONF
chown kmac:kmac /home/kmac/.config/environment.d/10-kmac.conf
chmod 0644 /home/kmac/.config/environment.d/10-kmac.conf

for unit in "${DST_PREFIX}"/lib/systemd/user/*; do
  ln -sfn "$unit" "/home/kmac/.config/systemd/user/$(basename "$unit")"
done
chown -h kmac:kmac /home/kmac/.config/systemd/user/*

# 5. Default GDM session for user 'kmac' ONLY
if [[ -d /var/lib/AccountsService/users ]]; then
  cat > /var/lib/AccountsService/users/kmac <<'ACCOUNTS'
[User]
Session=kmac
XSession=kmac
SystemAccount=false
ACCOUNTS
  chmod 0600 /var/lib/AccountsService/users/kmac
  chown root:root /var/lib/AccountsService/users/kmac
fi

echo "Deployed ${SRC_PREFIX} -> ${DST_PREFIX} and refreshed Kmac session for user 'kmac'."
