# GitHub star list

A curated list of projects worth starring, for a Linux
homelab that self-hosts its services, runs local LLMs, and
games on Linux. Grouped by what each project is for. Every
URL was checked live when the list was assembled.

A companion script, `scripts/git/star_github_list-v1.0.sh`,
stars everything on the list in one run.

## Running the fleet

- [pi-hole](https://github.com/pi-hole/pi-hole) — DNS
  filtering for the whole network
- [unbound](https://github.com/NLnetLabs/unbound) — the
  recursive resolver to pair with it
- [gitea](https://github.com/go-gitea/gitea) — a lightweight
  self-hosted git service
- [podman](https://github.com/containers/podman) —
  daemonless containers
- [ansible](https://github.com/ansible/ansible) and
  [ansible-lint](https://github.com/ansible/ansible-lint) —
  configuration management and its linter
- [traefik](https://github.com/traefik/traefik),
  [vaultwarden](https://github.com/dani-garcia/vaultwarden),
  [headscale](https://github.com/juanfont/headscale),
  [step-ca](https://github.com/smallstep/certificates),
  [uptime-kuma](https://github.com/louislam/uptime-kuma) —
  reverse proxy, password vault, mesh VPN control server,
  a private certificate authority, and uptime monitoring
- [prometheus](https://github.com/prometheus/prometheus),
  [grafana](https://github.com/grafana/grafana),
  [ntfy](https://github.com/binwiederhier/ntfy) — metrics,
  dashboards, and push notifications

## Local LLM bench

- [llama.cpp](https://github.com/ggml-org/llama.cpp) — the
  GGUF inference engine most local setups build on
- ollama — the friendly model runner (GitHub repo:
  ollama/ollama)
- [open-webui](https://github.com/open-webui/open-webui)
  and [searxng](https://github.com/searxng/searxng) — a
  chat front end and a private metasearch engine
- [huggingface_hub](https://github.com/huggingface/huggingface_hub)
  — the `hf` CLI for scripted model downloads
- [vllm](https://github.com/vllm-project/vllm) — the other
  serious serving engine
- [opencode](https://github.com/sst/opencode) — a terminal
  coding agent that runs on local models

## The second-brain method source — Jake Van Clief

GitHub name RinDig, author of the Interpretable Context
Methodology: a folder of markdown as an AI agent's second
brain.

- [icm-architect](https://github.com/RinDig/icm-architect)
  — the ICM Architect skill: design any process into an
  ICM workspace
- [Interpretable-Context-Methodology](https://github.com/RinDig/Interpretable-Context-Methodology)
  — the methodology itself: folder structure as agent
  architecture
- [agentless](https://github.com/RinDig/agentless) — build
  an agent or a team as a folder of markdown
- [cost-of-remembering](https://github.com/RinDig/cost-of-remembering)
  — research backing the approach: filesystem memory
  matches long-context accuracy on LongMemEval

## Toolchain and lint gates

- [shellcheck](https://github.com/koalaman/shellcheck),
  [gitleaks](https://github.com/gitleaks/gitleaks),
  [actionlint](https://github.com/rhysd/actionlint),
  [markdownlint](https://github.com/markdownlint/markdownlint),
  [pre-commit](https://github.com/pre-commit/pre-commit) —
  the lint and secret-scanning gates a careful repo runs
- [fastfetch](https://github.com/fastfetch-cli/fastfetch) —
  system information, straight from the machine
- [age](https://github.com/FiloSottile/age) — modern file
  encryption

## Security bench

- [trivy](https://github.com/aquasecurity/trivy) and
  [nuclei](https://github.com/projectdiscovery/nuclei) —
  vulnerability and template-based scanning
- [nmap](https://github.com/nmap/nmap),
  [zeek](https://github.com/zeek/zeek),
  [wazuh](https://github.com/wazuh/wazuh),
  [osquery](https://github.com/osquery/osquery) — network
  visibility and endpoint telemetry
- [sigma](https://github.com/SigmaHQ/sigma) — portable
  detection rules
- [SecLists](https://github.com/danielmiessler/SecLists)
  and [GTFOBins](https://github.com/GTFOBins/GTFOBins.github.io)
  — reference shelves

## Terminal quality of life

- [fzf](https://github.com/junegunn/fzf),
  [ripgrep](https://github.com/BurntSushi/ripgrep),
  [bat](https://github.com/sharkdp/bat),
  [fd](https://github.com/sharkdp/fd),
  [starship](https://github.com/starship/starship)
- [jq](https://github.com/jqlang/jq) and
  [yq](https://github.com/mikefarah/yq)
- [lazygit](https://github.com/jesseduffield/lazygit) and
  [lazydocker](https://github.com/jesseduffield/lazydocker)
- [tldr](https://github.com/tldr-pages/tldr) and
  [uv](https://github.com/astral-sh/uv) — Python tooling

## Backup and sync

- [restic](https://github.com/restic/restic) and
  [rclone](https://github.com/rclone/rclone) — encrypted
  backups and cloud sync
- [syncthing](https://github.com/syncthing/syncthing) —
  continuous peer-to-peer file sync

## Gaming

### Modding

- [marauders-pve](https://github.com/marauders-pve) — the
  GitHub org of the Marauders-PvE offline PvE mod
- [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) — the
  Unreal Engine scripting system

### Linux gaming core

- [Proton](https://github.com/ValveSoftware/Proton) and
  [proton-ge-custom](https://github.com/GloriousEggroll/proton-ge-custom)
- [lutris](https://github.com/lutris/lutris) and
  [MangoHud](https://github.com/flightlessmango/MangoHud)
- [gamescope](https://github.com/ValveSoftware/gamescope)
  — the SteamOS session compositor
- [umu-launcher](https://github.com/Open-Wine-Components/umu-launcher)
  — the unified Proton launcher Lutris and Heroic build on
- [Bottles](https://github.com/bottlesdevs/Bottles) — Wine
  prefix manager
- [HeroicGamesLauncher](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher)
  — Epic, GOG, and Amazon games in one launcher
- [steamtinkerlaunch](https://github.com/sonic2kk/steamtinkerlaunch)
  — launch-option tinkering wrapper for Steam and Proton
- [gamemode](https://github.com/FeralInteractive/gamemode)
  — a performance daemon
- [vkBasalt](https://github.com/DadSchoorse/vkBasalt) —
  Vulkan post-processing layer
- [SpecialK](https://github.com/SpecialKO/SpecialK) —
  frame-rate and latency toolkit

### Streaming

- [Sunshine](https://github.com/LizardByte/Sunshine) and
  [moonlight-qt](https://github.com/moonlight-stream/moonlight-qt)
  — stream games from a rig to anywhere in the house
- [chiaki-ng](https://github.com/chiaki-ng/chiaki-ng) —
  PlayStation remote play client

### Emulation

- [RetroArch](https://github.com/libretro/RetroArch)
- [dolphin](https://github.com/dolphin-emu/dolphin) —
  GameCube and Wii
- [pcsx2](https://github.com/PCSX2/pcsx2) — PS2
- [rpcs3](https://github.com/RPCS3/rpcs3) — PS3
- [shadPS4](https://github.com/shadps4-emu/shadPS4) — PS4
- [ppsspp](https://github.com/hrydgard/ppsspp) — PSP

### Console scene

- [GoldHEN](https://github.com/GoldHEN/GoldHEN) — the PS4
  homebrew payload
- [webMAN-MOD](https://github.com/aldostools/webMAN-MOD)
  — the PS3 essential

### Game servers

- [LinuxGSM](https://github.com/GameServerManagers/LinuxGSM)
  — dedicated game servers, managed from one CLI
- [pterodactyl panel](https://github.com/pterodactyl/panel)
  — the server management panel

### Build tuning

- [OpenRGB](https://github.com/CalcProgrammer1/OpenRGB) —
  one app for every device's lighting
- [LACT](https://github.com/ilya-zlobintsev/LACT) — AMD
  GPU control on Linux

## Video bench

- [yt-dlp](https://github.com/yt-dlp/yt-dlp),
  [FFmpeg](https://github.com/FFmpeg/FFmpeg),
  [obs-studio](https://github.com/obsproject/obs-studio)

## Reference shelves

- [awesome-selfhosted](https://github.com/awesome-selfhosted/awesome-selfhosted)
- [the-book-of-secret-knowledge](https://github.com/trimstray/the-book-of-secret-knowledge)
