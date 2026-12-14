#!/usr/bin/env bash
# sing-box VLESS + Reality + Vision one-shot node installer.
#
# What it does:
#   1. Detects CPU architecture and downloads the matching sing-box release.
#   2. Generates a UUID, a Reality X25519 key pair and a short-id.
#   3. Writes /etc/sing-box/config.json (VLESS + Reality + Vision inbound).
#   4. Installs and starts a systemd unit.
#   5. Prints the client parameters you need, plus firewall reminders.
#
# What it does NOT do: it never touches your cloud provider's security
# group / firewall rules. Open the port yourself (see the reminder it
# prints at the end).
#
# Usage:
#   sudo bash install.sh [PORT] [SNI_DOMAIN]
#   PORT        listen port, default 443
#   SNI_DOMAIN  Reality handshake target, default www.microsoft.com
#               Pick a real TLS 1.3 site that is reachable from the server
#               and not blocked where your clients live. Do not use a
#               domain you own unless it really serves TLS 1.3 there.
set -euo pipefail

PORT="${1:-443}"
SNI="${2:-www.microsoft.com}"
INSTALL_DIR="/usr/local/bin"
CONFIG_DIR="/etc/sing-box"
SING_BOX_VERSION="${SING_BOX_VERSION:-1.11.15}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root (sudo bash install.sh)." >&2
  exit 1
fi

# --- 1. architecture -------------------------------------------------------
case "$(uname -m)" in
  x86_64)        ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  armv7l)        ARCH="armv7" ;;
  *)
    echo "Unsupported architecture: $(uname -m)" >&2
    exit 1
    ;;
esac
echo "Architecture: $(uname -m) -> sing-box linux-${ARCH}"

# --- 2. download sing-box --------------------------------------------------
if command -v sing-box >/dev/null 2>&1; then
  echo "sing-box already installed: $(sing-box version | head -n1)"
else
  TARBALL="sing-box-${SING_BOX_VERSION}-linux-${ARCH}.tar.gz"
  URL="https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}/${TARBALL}"
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  echo "Downloading ${URL}"
  curl -fL --retry 3 -o "${TMP}/${TARBALL}" "$URL"
  tar -xzf "${TMP}/${TARBALL}" -C "$TMP"
  install -m 0755 "${TMP}/sing-box-${SING_BOX_VERSION}-linux-${ARCH}/sing-box" \
    "${INSTALL_DIR}/sing-box"
  echo "Installed: $(sing-box version | head -n1)"
fi

# --- 3. generate credentials ----------------------------------------------
UUID="$(sing-box generate uuid)"
KEYPAIR="$(sing-box generate reality-keypair)"
PRIVATE_KEY="$(printf '%s\n' "$KEYPAIR" | awk -F': ' '/PrivateKey/{print $2}')"
PUBLIC_KEY="$(printf '%s\n' "$KEYPAIR" | awk -F': ' '/PublicKey/{print $2}')"
SHORT_ID="$(sing-box generate rand --hex 4)"

if [ -z "$UUID" ] || [ -z "$PRIVATE_KEY" ] || [ -z "$PUBLIC_KEY" ]; then
  echo "Credential generation failed; check sing-box version." >&2
  exit 1
fi

# --- 4. server config ------------------------------------------------------
mkdir -p "$CONFIG_DIR"
cat > "${CONFIG_DIR}/config.json" <<EOF
{
  "log": { "level": "info", "timestamp": true },
  "inbounds": [
    {
      "type": "vless",
      "tag": "vless-in",
      "listen": "::",
      "listen_port": ${PORT},
      "users": [
        { "uuid": "${UUID}", "flow": "xtls-rprx-vision" }
      ],
      "tls": {
        "enabled": true,
        "server_name": "${SNI}",
        "reality": {
          "enabled": true,
          "handshake": { "server": "${SNI}", "server_port": 443 },
          "private_key": "${PRIVATE_KEY}",
          "short_id": ["${SHORT_ID}"]
        }
      }
    }
  ],
  "outbounds": [
    { "type": "direct", "tag": "direct" }
  ],
  "route": { "final": "direct" }
}
EOF
chmod 600 "${CONFIG_DIR}/config.json"
sing-box check -c "${CONFIG_DIR}/config.json"
echo "Config written and validated: ${CONFIG_DIR}/config.json"

# --- 5. systemd unit -------------------------------------------------------
cat > /etc/systemd/system/sing-box.service <<'UNIT'
[Unit]
Description=sing-box service
Documentation=https://sing-box.sagernet.org
After=network.target nss-lookup.target

[Service]
ExecStart=/usr/local/bin/sing-box run -c /etc/sing-box/config.json
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now sing-box
sleep 1
systemctl --no-pager --lines=5 status sing-box || true

# --- 6. report -------------------------------------------------------------
SERVER_IP="$(curl -fsS --max-time 5 https://api.ipify.org || echo '<YOUR_SERVER_IP>')"

cat <<EOF

================================================================
Node is up. Client parameters (fill these into client-template.json):

  server      ${SERVER_IP}
  port        ${PORT}
  uuid        ${UUID}
  flow        xtls-rprx-vision
  sni         ${SNI}
  public_key  ${PUBLIC_KEY}
  short_id    ${SHORT_ID}

Firewall reminder (this script does NOT change any of these):
  1. Cloud security group / provider firewall: allow inbound TCP ${PORT}.
  2. Host firewall if enabled:  ufw allow ${PORT}/tcp
                                firewall-cmd --add-port=${PORT}/tcp --permanent
  3. Reality is TCP-only here; no UDP rule is needed for the inbound.

Verify from a client after connecting:
  curl https://api.ipify.org    # should print ${SERVER_IP}
================================================================
EOF
