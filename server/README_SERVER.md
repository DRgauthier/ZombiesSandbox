# ZombiesPC Dedicated Home Server (Milestone 5)

Run this lightweight headless server on your home Windows or Linux PC (no GPU required).

## Quick Start

### Windows Home Server
1. Unzip `zombies-pc-m5-server-windows` into a folder (e.g., `C:\ZombiesServer\`).
2. *(Optional)* Edit `server_config.json` to customize `port`, `max_players` (1–4), `server_name`, or `auto_start_seconds`.
3. Double-click **`start_server.bat`** (or run `ZombiesPC_Server.exe --headless --server --port=7777`).
4. When Windows Defender Firewall prompts, allow **`ZombiesPC_Server.exe`** on Private & Public networks.

### Linux Home Server (Ubuntu / Debian / Mini-PC)
1. Unzip `zombies-pc-m5-server-linux` into a folder (e.g., `~/zombies-server/`).
2. Make binaries executable:
   ```bash
   chmod +x ZombiesPC_Server.x86_64 start_server.sh
   ```
3. Open UDP port `7777` (and `7778` for LAN discovery if desired):
   ```bash
   sudo ufw allow 7777/udp
   sudo ufw allow 7778/udp
   ```
4. Launch the server (or run inside `tmux` / `systemd`):
   ```bash
   ./start_server.sh
   ```

## CLI Override Flags
You can override `server_config.json` with command-line flags:
- `--port=7777` — UDP gameplay port (default `7777`)
- `--max-players=4` — Maximum human players `1..4` (default `4`)
- `--name="My Home Server"` — Display name in LAN browser and squad lobby
- `--upnp` — Attempt automatic UPnP port forwarding on startup
- `--auto-start=3` — Seconds to auto-deploy after all connected players check **Ready Up** (`0` = manual Lobby Leader start only)

## Network & Port Forwarding
- **Same Household / LAN:** No router changes needed. Players click **Discover LAN Games** in the Multiplayer Lobby (`[M]`) or connect via `ServerLocalIP:7777`.
- **External Internet Friends:** Forward **UDP Port 7777** *once* in your home router to your server PC's static Local LAN IP. Friends connect via `YourPublicIP:7777` or a free DDNS hostname (e.g. `zombies.duckdns.org:7777`). Guests never need to open ports.
