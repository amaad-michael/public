#!/usr/bin/env bash
# Star every repository in github_star_list.md (repo root) in
# one run, using the GitHub CLI. Dry run by default: it lists
# the repositories and stars nothing. With --apply it checks
# gh auth, asks for confirmation, then stars each repository
# and reports any failures by name. Idempotent.
set -u

repos=(
  "pi-hole/pi-hole"
  "NLnetLabs/unbound"
  "go-gitea/gitea"
  "containers/podman"
  "ansible/ansible"
  "ansible/ansible-lint"
  "traefik/traefik"
  "dani-garcia/vaultwarden"
  "juanfont/headscale"
  "smallstep/certificates"
  "louislam/uptime-kuma"
  "prometheus/prometheus"
  "grafana/grafana"
  "binwiederhier/ntfy"
  "ggml-org/llama.cpp"
  "ollama/ollama"
  "open-webui/open-webui"
  "searxng/searxng"
  "huggingface/huggingface_hub"
  "vllm-project/vllm"
  "sst/opencode"
  "RinDig/icm-architect"
  "RinDig/Interpretable-Context-Methodology"
  "RinDig/agentless"
  "RinDig/cost-of-remembering"
  "koalaman/shellcheck"
  "gitleaks/gitleaks"
  "rhysd/actionlint"
  "markdownlint/markdownlint"
  "pre-commit/pre-commit"
  "fastfetch-cli/fastfetch"
  "FiloSottile/age"
  "aquasecurity/trivy"
  "projectdiscovery/nuclei"
  "nmap/nmap"
  "zeek/zeek"
  "wazuh/wazuh"
  "osquery/osquery"
  "SigmaHQ/sigma"
  "danielmiessler/SecLists"
  "GTFOBins/GTFOBins.github.io"
  "junegunn/fzf"
  "BurntSushi/ripgrep"
  "sharkdp/bat"
  "sharkdp/fd"
  "starship/starship"
  "jqlang/jq"
  "mikefarah/yq"
  "jesseduffield/lazygit"
  "jesseduffield/lazydocker"
  "tldr-pages/tldr"
  "astral-sh/uv"
  "restic/restic"
  "rclone/rclone"
  "syncthing/syncthing"
  "UE4SS-RE/RE-UE4SS"
  "ValveSoftware/Proton"
  "GloriousEggroll/proton-ge-custom"
  "lutris/lutris"
  "flightlessmango/MangoHud"
  "ValveSoftware/gamescope"
  "Open-Wine-Components/umu-launcher"
  "bottlesdevs/Bottles"
  "Heroic-Games-Launcher/HeroicGamesLauncher"
  "sonic2kk/steamtinkerlaunch"
  "FeralInteractive/gamemode"
  "DadSchoorse/vkBasalt"
  "SpecialKO/SpecialK"
  "LizardByte/Sunshine"
  "moonlight-stream/moonlight-qt"
  "chiaki-ng/chiaki-ng"
  "libretro/RetroArch"
  "dolphin-emu/dolphin"
  "PCSX2/pcsx2"
  "RPCS3/rpcs3"
  "shadps4-emu/shadPS4"
  "hrydgard/ppsspp"
  "GoldHEN/GoldHEN"
  "aldostools/webMAN-MOD"
  "GameServerManagers/LinuxGSM"
  "pterodactyl/panel"
  "CalcProgrammer1/OpenRGB"
  "ilya-zlobintsev/LACT"
  "yt-dlp/yt-dlp"
  "FFmpeg/FFmpeg"
  "obsproject/obs-studio"
  "awesome-selfhosted/awesome-selfhosted"
  "trimstray/the-book-of-secret-knowledge"
)

mode="dry-run"
if [[ $# -eq 1 && $1 == "--apply" ]]; then
  mode="apply"
elif [[ $# -ne 0 ]]; then
  printf 'Usage: %s [--apply]\n' "$0" >&2
  exit 2
fi

printf '%s repositories in the star list.\n' "${#repos[@]}"
printf 'Excluded: github.com/marauders-pve is an organization, and organizations cannot be starred.\n'

if [[ $mode == "dry-run" ]]; then
  printf 'Dry run only. Nothing was starred. Re-run with --apply to star them.\n'
  printf '%s\n' "${repos[@]}"
  exit 0
fi

if ! command -v gh >/dev/null 2>&1; then
  printf 'gh is not installed or not on PATH. Nothing was starred.\n' >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  printf 'gh is not authenticated. Run gh auth login first. Nothing was starred.\n' >&2
  exit 1
fi

printf 'Star all %s repositories as the authenticated GitHub user? [y/N] ' "${#repos[@]}"
read -r answer
answer_lc=$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')
if [[ $answer_lc != "y" && $answer_lc != "yes" ]]; then
  printf 'Aborted. Nothing was starred.\n'
  exit 0
fi

ok=0
failed=()
for repo in "${repos[@]}"; do
  if gh api --method PUT "user/starred/$repo" --silent; then
    ok=$((ok + 1))
    printf 'starred %s\n' "$repo"
  else
    failed+=("$repo")
    printf 'FAILED %s\n' "$repo" >&2
  fi
done

printf 'Done: %s starred, %s failed.\n' "$ok" "${#failed[@]}"
if [[ ${#failed[@]} -gt 0 ]]; then
  printf 'Failed repositories:\n' >&2
  printf '%s\n' "${failed[@]}" >&2
  exit 1
fi
