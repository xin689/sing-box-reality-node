# sing-box Reality Node

One-shot deployment of a sing-box **VLESS + Reality + Vision** node: the
installer detects the CPU architecture, downloads sing-box, generates a
UUID / Reality key pair / short-id, writes the server config, installs a
systemd unit, and prints ready-to-paste client parameters. No domain and
no TLS certificate of your own are required — Reality borrows the TLS
handshake of a real site you point it at.

## 中文简介

sing-box VLESS+Reality+Vision 节点一键部署：脚本自动识别架构、下载
sing-box、生成 UUID 与 Reality 密钥对、写服务端配置、装 systemd
服务，最后打印客户端参数。不需要自己的域名和证书——Reality 借用真实
站点的 TLS 握手。脚本绝不自动改云厂商安全组，只打印提醒，开端口
这一步留给你自己确认。

## How it works

- **VLESS** is the transport protocol; **Vision** (`xtls-rprx-vision`)
  pads the inner TLS handshake so the traffic shape looks like ordinary
  HTTPS.
- **Reality** answers unauthenticated probes by relaying them to a real
  TLS 1.3 site (the SNI target), so an outside scanner sees a genuine
  website. Only clients presenting the right public key + short-id get
  the proxy.
- The node listens on one TCP port (443 by default). There is no UDP
  inbound to open.

## Features

- Architecture detection (`amd64` / `arm64` / `armv7`) and pinned
  sing-box release download; skips the download if sing-box is present.
- Generates UUID, X25519 Reality key pair and short-id with sing-box's
  own generators — no extra tooling.
- Validates the generated config with `sing-box check` before starting.
- systemd unit with restart-on-failure and a raised file-descriptor limit.
- Prints client parameters plus firewall reminders; it never modifies
  cloud security groups or host firewall rules for you.
- Server config is written mode `600` (it contains the private key).

## Install / Usage

On a fresh Linux VPS (Debian/Ubuntu family assumed; `curl` and `systemd`
required):

```bash
sudo bash install.sh            # port 443, SNI www.microsoft.com
sudo bash install.sh 8443 www.apple.com
```

Pin a different sing-box release with `SING_BOX_VERSION=x.y.z`.

Then open the port in your cloud security group and host firewall (the
installer prints the exact commands), and fill the printed parameters
into `client-template.json` on the client:

```bash
# client side, after editing the placeholders
sing-box run -c client.json
curl -x socks5://127.0.0.1:2080 https://api.ipify.org
```

The last command must print your server's IP — that is the end-to-end
proof the node works. Also confirm the service survives a reboot:
`systemctl is-enabled sing-box` should say `enabled`.

## Repository structure

```
.
├── install.sh            # server one-shot installer
├── client-template.json  # client config with placeholders
├── LICENSE
└── .gitignore            # keeps real configs/keys out of git
```

## Common pitfalls

- **SNI choice** — the target must be a real site serving TLS 1.3 + HTTP/2,
  reachable from the server, and ideally not blocked or throttled where
  your clients are. A dead or TLS-1.2-only target breaks the handshake
  for everyone, legitimate clients included.
- **Two firewall gates** — cloud security group *and* host firewall
  (ufw/firewalld/iptables) both have to allow the port. The classic
  symptom of missing one is a clean TCP timeout with nothing in the
  sing-box log.
- **Clock skew** — Reality authentication is time-sensitive. Keep NTP on
  (`timedatectl set-ntp true`); a server clock off by minutes causes
  handshakes to fail in ways that look like blocking.
- **UDP** — this inbound is TCP-only. If an app needs UDP (calls, games,
  QUIC), it will not ride this node unless you add a separate UDP-capable
  inbound; do not assume "connected" means UDP works.
- **Key hygiene** — the private key lives only in
  `/etc/sing-box/config.json` (mode 600). Clients get the *public* key.
  Never commit a filled-in config; `.gitignore` already excludes them.

## Roadmap

- Optional multi-user mode (several UUIDs, per-user short-ids).
- `--uninstall` flag that removes the unit, binary and config.
- A client-side latency/throughput smoke test script.
- IPv6-only server notes and DNS64 caveats.

## Contributing

Issues and pull requests are welcome. Keep the safety posture: the
installer must never silently change cloud firewall rules, and no real
credentials, IPs or domains may appear in examples — placeholders only.

## License

MIT — see [LICENSE](LICENSE).
