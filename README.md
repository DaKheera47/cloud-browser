# Cloud Browser

Self-hosted [LinuxServer Chromium](https://github.com/linuxserver/docker-chromium) and [Selkies](https://docs.linuxserver.io/selkies/) for Docker Desktop on Windows with Linux containers (amd64). This is one personal Chromium session: devices share the same profile and open browser state. With Selkies sharing disabled, a new connection takes over the active stream.

- **Windows host only by default:** [http://127.0.0.1:19477/](http://127.0.0.1:19477/). Open this on the server in Edge or Chrome; Chromium-based clients treat loopback as a secure context.
- **Optional remote access:** A native Windows `cloudflared` connector can forward to `http://127.0.0.1:19477` after you set up Cloudflare Access. Cloudflare terminates HTTPS. Selkies uses WebSockets; it needs no additional published port or UDP listener. The container's self-signed HTTPS port `3001` is not published.

## Start, stop, and update

Run from PowerShell in the repository directory on the server:

```powershell
docker compose up -d --wait
docker compose ps
docker compose logs --tail 80 chromium egress
```

Use `docker compose stop` to stop both services or `docker compose down` to remove the containers and project network. Both preserve the profile. After backing up, update with `docker compose pull` followed by `docker compose up -d --wait`. Re-test `chrome://sandbox`, the local stream, public browsing, and private-network restrictions after updates. Keep Docker Desktop's existing startup configuration in place; the containers use `unless-stopped`, which only takes effect once Docker itself is running.

Chromium is capped at 2.5 CPUs, 3 GiB RAM, and 512 PIDs with 1 GiB `/dev/shm`. Selkies encodes in software, starts at 30 FPS, and resizes with the client. JPEG is available if a client cannot play H.264. The egress guard is capped at 0.25 CPU, 64 MiB and 32 PIDs. The application timezone is `Europe/London`.

## Optional Cloudflare setup

These instructions assume a remotely managed tunnel and a native Windows connector on the same host. Choose a hostname in your Cloudflare zone, such as `browser.example.com`. Copy `.env.example` to `.env`, set `BROWSER_PUBLIC_ORIGIN` to the exact `https://` origin without a trailing slash, and run `docker compose up -d --wait` to apply it.

1. In **Zero Trust → Access controls → Applications**, select **Create new application → Self-hosted and private → Add public hostname**. Enter your chosen hostname and leave the path blank to protect the entire hostname. Give it a name, such as `Cloud Browser`.
2. Before saving, add a single **Allow** policy with **Include → Emails → your exact authorized sign-in email**. Select your existing identity provider or **One-time PIN** for that email. Remove any broad, wildcard, Bypass, or Service Auth policies on this application. Check for overlapping Access apps that could override the policy on specific paths. Save the app. Its settings show the **Application Audience (AUD)** if needed by the tunnel UI.
3. In **Networking → Tunnels** ([dashboard](https://dash.cloudflare.com/?to=/:account/tunnels)), select the existing healthy Windows tunnel. In some dashboard layouts the list is under **Zero Trust → Networks → Connectors → Cloudflare Tunnels**.
4. On **Routes → Add route → Published application** (or **Published application routes → Add**), enter the same hostname, leave **Path** blank, and set the service to **HTTP**, `127.0.0.1:19477`. In **Additional application settings → Access**, enable **Protect with Access** and select the `Cloud Browser` application. If the UI asks for values, use your Zero Trust **team name** and the app's **AUD**. This makes `cloudflared` validate the Access JWT on HTTP requests, including the WebSocket upgrade. Cloudflare normally creates the proxied DNS record on save. If the UI requires saving the route before configuring JWT validation, run `docker compose stop chromium` first and use `docker compose up -d --wait` after validation is enabled.
5. Verify WebSockets are enabled under the zone's **Network → WebSockets** (normally on). The stream uses `/api/websockets` on the same HTTPS origin. Exclude the hostname from any aggressive cache or rewrite rules. Do not add a router or firewall port forward.
6. Before signing in, try the public URL in a private window. It should return the Access login page or denial. Confirm an anonymous request to upgrade `/api/websockets` cannot get `101 Switching Protocols`. Sign in with the authorized identity and verify `101` in browser developer tools. Also verify a different identity is denied. Disable the published route if any unauthenticated request gets through.

## Profile and backups

The profile lives in the `cloud-browser_profile` Docker named volume, mounted at `/config`; Chromium's data is `/config/.config/chromium`. This keeps Linux file ownership, locks, symlinks, and Unix sockets on Docker's Linux filesystem instead of an NTFS bind mount. Cookies, bookmarks, extensions, and site data are retained. Sites still control when their own sessions expire. Chromium batches cookie writes, so give a new sign-in time to settle before a planned restart or backup. For tab restoration, use Chromium's **Settings → On startup → Continue where you left off**.

Back up with Chromium stopped so its databases are consistent. The archive goes under this project; it contains sensitive session data. Keep backups private, encrypted if copied off the server, and excluded from version control.

```powershell
$backupDir = (New-Item -ItemType Directory -Path .\backups -Force).FullName
$archive = 'profile-{0}.tar.gz' -f (Get-Date -Format yyyyMMdd-HHmmss)
docker compose stop chromium
try {
    docker run --rm --network none --entrypoint tar `
        --mount 'type=volume,source=cloud-browser_profile,target=/config,readonly' `
        --mount "type=bind,source=$backupDir,target=/backup" `
        lscr.io/linuxserver/chromium:latest `
        --exclude=./.XDG --exclude=./.cache -czf "/backup/$archive" -C /config .
    if ($LASTEXITCODE -ne 0) { throw 'Backup failed; do not rely on this archive.' }
} finally {
    docker compose up -d --wait
}
```

For a factory reset, make a backup, run `docker compose down`, then `docker volume rm cloud-browser_profile`. That volume removal deletes the saved browser profile. Use `docker compose up -d --wait` to create a fresh one. To restore instead, run `docker compose create` to create an empty volume and stopped containers, then run the offline helper below. Use only archives you trust, and use an empty volume so old and restored profiles cannot mix.

```powershell
$backupDir = (Resolve-Path .\backups).Path
$archive = 'profile-YYYYMMDD-HHMMSS.tar.gz'  # Replace with the archive filename.
docker run --rm --network none --entrypoint tar `
    --mount 'type=volume,source=cloud-browser_profile,target=/config' `
    --mount "type=bind,source=$backupDir,target=/backup,readonly" `
    lscr.io/linuxserver/chromium:latest -xzf "/backup/$archive" -C /config
if ($LASTEXITCODE -ne 0) { throw 'Restore failed; inspect the volume before starting Chromium.' }
docker compose up -d --wait
```

## Isolation and limits

- The Chromium container has its own mount and PID namespaces. It is not privileged, has no host desktop or Docker socket, and mounts no unrelated project or Windows directories. `HARDEN_DESKTOP` and `HARDEN_OPENBOX` disable the terminal, sudo and desktop controls. Selkies command handling, app launcher UI, file transfer, printing, sharing, microphone and webcam are off. Clipboard sync is text-only and travels in both directions. A download inside Chromium stays in the container.
- LinuxServer's stock launcher passes `--no-sandbox`. `launch-chromium.sh` replaces it with a sandboxed launch. `chromium-seccomp.json` derives from the [Docker Engine 29.9.2 default profile](https://github.com/moby/moby/blob/docker-v29.9.2/vendor/github.com/moby/profiles/seccomp/default.json) with exact `clone` and `unshare` argument rules for Chromium on amd64. Normal Docker filtering and `no-new-privileges` stay on. The running renderer uses nested PID namespaces and its own seccomp filters. Keep this profile current with Docker; do not use `seccomp=unconfined` as a workaround. The upstream profile license is included alongside it.
- The `egress` container installs a default-deny firewall only in the browser's dedicated network namespace. Only the guard has `NET_ADMIN`; Chromium has neither `NET_ADMIN` nor `NET_RAW`. The guard allows public IPv4 web traffic on TCP 80/443 and DNS to `1.1.1.1` only. It blocks private, CGNAT, Docker, Radmin VPN, link-local and IPv6 paths. To block router hairpin access to your own public IPv4 address, put that address on one line in the ignored `egress/wan-ip` file. Add other internal ranges to `egress/firewall.sh` as needed. Reapply with `docker compose up -d --force-recreate --wait`. IPv6-only sites, QUIC, and nonstandard public web ports will not work with this policy. Services exposed through separate public hostnames should keep their own authentication.
- Loopback access is trusted: local Windows processes can reach Selkies without Cloudflare Access. Do not expose the local origin by any other route. Docker isolation and the Chromium sandbox reduce access, but share the Linux VM kernel and do not provide dedicated-VM isolation. Anyone authorized to this Selkies session can use all accounts signed in to Chromium.

## Troubleshooting and validation

- **Blank screen / video:** Use the exact loopback URL on the server or the public HTTPS URL after publishing. Verify `/api/websockets`, try JPEG in the Selkies video settings and check `docker compose logs --tail 80 chromium`. On mobile, use Selkies' on-screen keyboard and touch/trackpad buttons. Safari may need a tap to start audio and an explicit clipboard prompt or the sidebar Clipboard control.
- **No sites load:** Run `docker compose exec chromium curl -fsSI https://example.com/`. Check the guard with `docker compose exec egress iptables -vnL`, and the resolver with `docker compose exec chromium cat /etc/resolv.conf`. Do not attach the Chromium service to an existing app network to fix connectivity.
- **Cloudflare 502:** Confirm `curl.exe -fsS -o NUL http://127.0.0.1:19477/` works on the server and the existing connector is healthy. Check that the route uses HTTP, the exact IPv4 loopback port, and no path. If login works but streaming fails, check the WebSocket response, `BROWSER_PUBLIC_ORIGIN`, and the Access application audience.

After deployment, check that the local endpoint and stream work, `chrome://sandbox` reports an active sandbox, and Chromium can browse public websites but cannot reach your LAN or other containers. After publishing, repeat the stream and input checks over public HTTPS, including touch, clipboard, and audio on mobile.
