# Homelab Firewall Guide v1.6

Per-server host firewall setup for the whole homelab: what each server runs, which
ports that actually requires, one run-once script per server, and how to verify the
result. Prepared 2026-11-09.

Sources: the firewall configurations documented in homelab-master-consolidated v1.8
(Firewall Configuration section), cross-checked line by line against the running
services documented in homelab-services v1.10 and the master node table, plus two
newer decisions of record: the native observability deployment on neo1 (2026-10-18)
and the node_exporter rollout pin (2026-10-26). The scripts live in this repository at
`scripts/network/` (one file per host, named in the table at the end of
this guide); this guide is their companion document.

Scope note: accuracy was confirmed against the documentation set, which is the
record of what runs where; no live host was queried. Each script verifies its
own result on the host when it runs, and the walkthrough adds a check from a
second host before you move on.

Version 1.1 (2026-11-09): added the table of contents and the host-by-host rules table; server listings sorted into fleet order (pi0, pi1, pi2, pi3, pi4, neo1, cpu-llm, gpu-llm) throughout.

Version 1.3 (2026-11-09): pi1's egress chain gains the terminal DROP its documented siblings already had (pi1 script v1.1), closing the last intent-without-enforcement gap in the fleet. The script header carries a pre-run check: the documented accepts contain no mail ports, so if Vaultwarden on pi1 sends SMTP mail it works today only because nothing drops it; confirm before running. Its self-verification now asserts the DROP is present in the live direct rules.

Version 1.2 (2026-11-09): strict egress for the four UFW hosts whose documented outbound pins were decorative under an allow-outgoing default (Michael's direction). The pi0, pi4, pi2, and cpu-llm scripts are now v1.1: default deny outgoing, with the documented pins as the egress policy, verified against `ufw status verbose`. One functional addition beyond the pins, on the DNS pair only: outbound 53 (udp and tcp) to any, because Unbound performs pure recursion to root authoritative servers (homelab-services v1.10, finding F6, operator-confirmed); pins-only egress would have stopped pi0 and pi4 resolving for the whole LAN. neo1's script is unchanged: its documented set carries no outbound pins, so there was no pin issue to fix. Each v1.1 script passed the same 13-leg battery as the original set.

Version 1.4 (2026-11-19): re-audit of all eight scripts against the current record (homelab-services v1.18, homelab-master-consolidated v1.11). No script changed: every rule set still matches the record host for host, and the rebuilt behavioral battery passes 104/104 (see Testing). Finding 5's scope question and pi1's SMTP pre-run check are recorded as settled/cleared, and the Re-audit section below records the discrepancies found in the record itself. (The filename keeps its v1.3 name in this pass so existing citations keep resolving; the version of record is this heading.)

Version 1.5 (2026-12-03): deep sweep at Michael's direction, widened beyond the eight scripts to every firewall script in the public repo. No per-host script changed; the battery was rebuilt a third time and is kept this time (see Testing), and the Re-audit 2026-12-03 section records the sweep, the loopback question settled from firewalld's own source, and the four findings in the repo's firewall scripts.

Version 1.6 (2026-12-04): the repo edition. The eight scripts are no longer
reproduced in full at the end of this guide: they live in this repository
at `scripts/network/` under the names in the table at the end of this
guide, and the repo copies are the single canonical set. Workspace-local
references are removed, the walkthrough names the repo files, and the
Re-audit 2026-12-03 section gains the resolution of its four findings.

## Contents

- [The fleet at a glance](#the-fleet-at-a-glance)
- [The rules, host by host](#the-rules-host-by-host)
- [Accuracy review: what the docs got wrong, and what the scripts do instead](#accuracy-review-what-the-docs-got-wrong-and-what-the-scripts-do-instead)
- [Re-audit 2026-11-19](#re-audit-2026-11-19)
- [Re-audit 2026-12-03](#re-audit-2026-12-03)
- [How the scripts keep you safe](#how-the-scripts-keep-you-safe)
- [Testing](#testing)
- [Walkthrough](#walkthrough)
- [Per-host notes](#per-host-notes)
- [The scripts](#the-scripts)

## The fleet at a glance

| Host | IP | OS family | Tool | Inbound services (LAN unless noted) |
| --- | --- | --- | --- | --- |
| pi0 | 192.168.0.100 | RPi OS | UFW | SSH 22, DNS 53, Pi-hole UI 80, Unbound 5335 (loopback), Cockpit 9090, node_exporter 9100 (from neo1) |
| pi1 | 192.168.0.101 | Rocky 10.2 | firewalld | SSH 22, Gitea 3000 + 2222, Vaultwarden 8222, Cockpit 9090, node_exporter 9100 (from neo1) |
| pi2 | 192.168.0.102 | RPi OS | UFW | SSH 22, HTTP 80, HTTPS 443, MariaDB 3306 denied, Cockpit 9090, node_exporter 9100 (from neo1) |
| pi3 | 192.168.0.103 | Rocky 10.3 | firewalld | SSH 22, HTTP 80, HTTPS 443, MariaDB 3306 dropped, Jenkins 8080, Cockpit 9090, node_exporter 9100 (from neo1) |
| pi4 | 192.168.0.104 | RPi OS | UFW | same as pi0 (the DNS pair is symmetric) |
| neo1 | 192.168.0.105 | Armbian | UFW | SSH 22, Prometheus 9091, node_exporter 9100, ntfy 8081, Grafana 3002, spare DNS 53 |
| cpu-llm | 192.168.0.226 | Linux Mint | UFW | SSH 22, llama.cpp 8080, Cockpit 9090, node_exporter 9100 (from neo1) |
| gpu-llm | 192.168.0.227 | Nobara | firewalld | SSH 22, Open WebUI 8080, Ollama 11434, SearXNG 8888, Cockpit 9090, node_exporter 9100 (from neo1) |

## The rules, host by host

Every inbound rule each script applies. LAN means 192.168.0.0/24.

| Host | Port | Service | Reachable from |
| --- | --- | --- | --- |
| pi0 (.100) | 22 | SSH | LAN |
| | 53 udp/tcp | DNS (Pi-hole) | LAN |
| | 80 | Pi-hole web UI | LAN |
| | 5335 udp/tcp | Unbound | loopback only |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |
| pi1 (.101) | 22 | SSH | LAN |
| | 3000 | Gitea web | LAN |
| | 2222 | Gitea SSH | LAN |
| | 8222 | Vaultwarden | LAN |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |
| pi2 (.102) | 22 | SSH | LAN |
| | 80 / 443 | Apache | LAN |
| | 3306 | MariaDB | **denied to everyone** |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |
| pi3 (.103) | 22 | SSH | LAN |
| | 80 / 443 | Apache | LAN |
| | 3306 | MariaDB | **dropped from everyone** |
| | 8080 | Jenkins | LAN |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |
| pi4 (.104) | | identical to pi0, rule for rule | |
| neo1 (.105) | 22 | SSH | LAN |
| | 9091 | Prometheus | LAN |
| | 9100 | node_exporter | LAN |
| | 8081 | ntfy | LAN |
| | 3002 | Grafana | LAN |
| | 53 udp/tcp | spare DNS | LAN |
| | 9093 / 9115 | Alertmanager / Blackbox | loopback only, no rule |
| cpu-llm (.226) | 22 | SSH | LAN |
| | 8080 | llama.cpp | LAN |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |
| gpu-llm (.227) | 22 | SSH | LAN |
| | 8080 | Open WebUI | LAN |
| | 11434 | Ollama API | LAN |
| | 8888 | SearXNG | LAN |
| | 9090 | Cockpit | LAN |
| | 9100 | node_exporter | neo1 (.105) only |

The pattern underneath: default deny incoming on every host, nothing reachable
from outside the LAN, and node_exporter answers to neo1 alone everywhere except
on neo1 itself. On egress, pi3 and gpu-llm get default-deny outbound per their
documented chains, and since v1.2 the UFW hosts pi0, pi2, pi4, and cpu-llm do
too, with their documented pins as the allowlist; pi1's chain terminates in a
DROP since v1.3, on the same principle. neo1 keeps its documented
allow-outgoing default (its set has no pins).

| Host | Outgoing default | Allowed out |
| --- | --- | --- |
| pi0 | deny | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair, DNS 53 to any (Unbound recursion) |
| pi1 | deny (terminal DROP in the chain, script v1.1) | SSH to the LAN, HTTP/HTTPS, DNS to the pair, NTP, loopback |
| pi2 | deny | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair |
| pi3 | deny (documented chain) | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair |
| pi4 | deny | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair, DNS 53 to any (Unbound recursion) |
| neo1 | allow (as documented) | unrestricted |
| cpu-llm | deny | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair |
| gpu-llm | deny (documented chain) | NTP 123, HTTP/HTTPS 80/443, DNS 53 to the pair |

## Accuracy review: what the docs got wrong, and what the scripts do instead

The documented configurations were mostly right. Six findings came out of the
cross-check; each is corrected in the scripts and recorded here.

1. **node_exporter was allowed from the wrong host, everywhere.** Every documented
   rule set lets 9100 in from 192.168.0.101 (pi1), and pi1's own configuration is
   built as if pi1 were the scraper (loopback-only input, outbound rules to every
   node's 9100). That was the pre-2026-10-18 design. The fleet Prometheus runs on
   neo1 (192.168.0.105) today, and the 2026-10-26 rollout decision pins "9100 from
   .105 only". All eight scripts allow 9100 from neo1 only; pi1 takes the same rule
   as everyone else and its five outbound scraper rules are removed.

1. **pi3 had no rule for Jenkins.** homelab-services documents the Jenkins web UI
   at `http://192.168.0.103:8080` as a running service, but pi3's documented rule set
   never opens 8080. The pi3 script adds it, LAN-scoped like its other services.
   (pi3's script runs after its rebuild; see the walkthrough.)

1. **pi1 opened 80 and 443 to nothing.** The master config grants http and https
   on pi1, but no running service answers there: homelab-services is explicit that
   Gitea is direct on 3000 with no reverse proxy in front, and Vaultwarden is
   on 8222. The pi1 script drops both rules.

1. **neo1's spare DNS could not receive queries.** The as-deployed 2026-10-18 rule
   set for neo1 (22, 9091, 9100, 8081, 3002) has no DNS rule, yet neo1 carries the
   warm-spare Pi-hole + Unbound pair, and the rollout's required-services list
   names DNS on the neo1 warm spare. A spare that needs a firewall edit in the
   middle of a DNS failover is not a spare, so the neo1 script adds 53 (udp and
   tcp) from the LAN. This is the one deliberate addition beyond the documented
   sets; everything else is a correction or a faithful copy.

1. **Vaultwarden's scope conflicts between the two docs.** The master firewall
   config scopes 8222 to the LAN; the homelab-services install section scopes it
   to neo1 (192.168.0.105) only. The port is not in dispute, only the source. The
   pi1 script ships the LAN scope (the firewall section is the firewall-specific
   source, and your clients sync from your own devices on the LAN). If the
   neo1-only design is the intent, change one word in the script before running:
   the 8222 rule's source from 192.168.0.0/24 to 192.168.0.105. Flagged here so the
   choice is yours on the record, not buried in a script.
   **Settled later the same day (2026-11-09) by Michael's decision: full LAN
   access.** The services manual's install steps were corrected to match (its
   v1.12) and the master records the settlement from v1.9 on. The pi1 script
   already ships the settled scope; nothing needs changing before it runs.
   Vaultwarden itself is not yet deployed, so the rule is standing design for
   its future install.

1. **Not deployed, so not opened.** step-ca on neo1 (9000) appears in
   homelab-services with a UFW rule, but step-ca belongs to the Extended
   Observability Stack, which is documented design and not deployed (the services
   doc's own finding F1 confirms no part of that stack runs on neo1). It is left
   out of neo1's script; it joins the rule set if and when that stack deploys
   (neo1 runbook, Phase 5 territory).

Two smaller notes. The master table labels pi2 "Debian 12, PHP 8.2"; pi2 actually
runs Raspberry Pi OS on the Debian 13 base with PHP 8.4.27 (verified 2026-11-09).
No rule depends on it. And pi3's documented outbound chain is default-deny with no
egress rule for Gitea on pi1 (3000/2222): if a Jenkins job on pi3 ever checks out
from pi1, it will be blocked until that rule is added deliberately. The script
keeps the documented egress set unchanged; the gap is recorded here rather than
patched silently.

## Re-audit 2026-11-19

All eight scripts were re-verified against the current record
(homelab-services v1.18 and homelab-master-consolidated v1.11, whose Firewall
Configuration section carries the 2026-11-09 corrections forward). Every
script's applied rule set matches the record host for host; no script needed
a change. The battery was re-run in full against a rebuilt stub harness (the
original harness did not survive; the rebuilt one models the same UFW and
firewall-cmd state semantics): 104 of 104 legs pass, ShellCheck clean on all
eight. Three record-level discrepancies were found, none of them in the
scripts:

- **The master's pi1 firewall block omits the node_exporter rule.** Master
  v1.11's pi1 Configuration block lists no 9100 rich rule, although its own
  v1.9 correction note mandates "9100 scraped by neo1 (.105) everywhere" and
  its pi1 node section lists node_exporter on :9100. The pi1 script carries
  the rule (from .105 only), as do the pi3 and gpu-llm blocks. The block is
  the outlier; the fix is owed in the master doc, not the script.
- **The DNS trio's resolver is containerized now.** Since the 2026-11-11
  fleet migration, pi0, pi4, and neo1 run Pi-hole + Unbound as Docker
  containers, and the current stack's Unbound publishes no host port
  (homelab-services v1.18). The pi0/pi4 scripts' loopback 5335 rules remain
  the documented host-level design and are harmless, and Docker-published
  ports (53, 80) are in any case not gated by UFW's INPUT rules, because
  Docker programs its own chains. The scripts faithfully encode the
  documented configuration; treat the second-host checks in the walkthrough
  as the real verification on those three hosts.
- **gpu-llm's node_exporter is a plan, not a process.** The record lists
  :9100 among gpu-llm's services and its script allows the port from neo1,
  matching the documented target state. Live evidence (2026-11-11) shows the
  exporter is not yet installed on gpu-llm; that install is parked under the
  home LLM servers runbook. The rule is correct for the
  documented state and needs no change.

## Re-audit 2026-12-03

Deep sweep at Michael's direction: all eight scripts re-verified against the
current record (homelab-services v1.18, plus everything that changed after the
2026-11-19 re-audit: pi3's rebuild on 2026-12-01 restored the same LAMP +
Jenkins + node_exporter set the pi3 script encodes; Gitea went live on pi1 the
same day on ports 3000/2222, which the pi1 script already carried; the Pi-hole
2026.11.0 rollout changed no ports; TelltaleDNS is not yet deployed and will
bind 53, already allowed on the three DNS hosts). No script changed: every
rule set still matches the record host for host. The plan's sha256 pins match
the files on disk, and the script texts reproduced at the end of this guide
are byte-identical to the files.

The behavioral battery was rebuilt a third time and extended past the
per-host set to the repo's firewall scripts (135 legs in all; see Testing).
The per-host legs assert the exact end state of a full apply against this
guide's own rules tables, not against the scripts' text, and include a
silent-drop sabotage leg that each script's self-verification must catch, and
a mutant control (pi1 with its 2222 rule deleted) that the battery catches.
One question the earlier passes never asked was settled from firewalld's own
source: pi3 and gpu-llm carry no loopback accept in their egress chains while
pi1 does. That is not a defect — firewalld 2.3.0's nftables backend accepts
loopback output, and established/related traffic, in the base OUTPUT chain
before any direct rule is consulted, so pi1's explicit loopback rule is
redundant rather than load-bearing, and local services on pi3 and gpu-llm
(MariaDB on loopback, Open WebUI calling Ollama) are not cut by the terminal
DROP.

The wider sweep found its drift outside this set, in the public repo:

- **The admin toolkit's audit reports an unprotected host as protected.**
  `scripts/linux_admin_toolkit/14-firewall_audit/firewall_audit_local.sh`
  tests UFW's status line with the case pattern `*active*`, which also
  matches "Status: inactive": with firewalld stopped, UFW inactive, and no
  nftables or iptables rules, the script still concludes "RESULT: firewall
  ACTIVE". Proven behaviorally against a stubbed inactive UFW. Its Ansible
  group form carries the same substring test, but there it only gates a
  display task, so it produces no false verdict.
- **The repo's GPU box script has drifted from the record.**
  `scripts/network/gpu_box_firewall_setup-v1.1.sh` opens port 3000 labeled
  "Open WebUI" (Open WebUI is on 8080 per homelab-services v1.18) and omits
  8080, SearXNG 8888, and node_exporter 9100; the scripts/network README
  repeats the stale set. Run today it would firewall off two live services
  and open a port nothing listens on.
- **The repo's OptiPlex script is incomplete against the record.**
  `scripts/network/optiplex_firewall_setup-v1.1.sh` omits node_exporter 9100,
  sets no default policies (it relies on UFW's factory defaults without
  verifying them), and enables UFW before adding the SSH rule, against the
  fleet's SSH-first convention.
- **The observability kit's UFW script predates the warm-spare completion.**
  `ansible/playbooks/observability/files/scripts/ufw.sh` still encodes the
  as-deployed 2026-10-18 neo1 set without the DNS allowances this guide's
  neo1 script adds; re-applying the kit would not remove the DNS rules (it
  only adds), but the kit no longer encodes neo1's full policy.

Checked and cleared in the same sweep: the three Ansible firewall playbooks,
their README, and the bash form `fleet_firewall.sh` mirror each other exactly
(port lists verified from the playbooks' own variables); the Jenkins
playbook's port 50000 is opt-in only (`-e with_agent_port=true`), so its
default firewall footprint matches pi3's policy; the network and container
forms of firewall_audit behave correctly, including the container form's
no-active-firewall FLAG. No repo file was changed by this sweep; the four
findings above are recorded for Michael's direction (a fix package or
retirement of the drifted scripts). The per-host scripts in this guide
remain the canonical rule sets for the fleet.

Resolution (2026-12-03, after this re-audit): all four findings were fixed
in the same day's landings (PR #186). The two drifted per-box scripts were
deleted and replaced by this guide's per-host set in `scripts/network/`,
the toolkit audit's UFW status test was corrected, and the observability
kit's `ufw.sh` gained neo1's DNS allowances (ports 53 udp/tcp from the
LAN), bringing it up to neo1's full policy.

## How the scripts keep you safe

Every script, UFW and firewalld alike, is built the same way:

- **Right-host guard.** The script refuses to run unless the target server's IP is
  actually assigned to the machine it is running on. Running pi4's script on pi0
  by mistake is a refusal, not a misconfigured DNS server.
- **Right-family guard.** UFW scripts refuse on non-Debian-family systems,
  firewalld scripts refuse on non-RHEL-family systems (checked against
  /etc/os-release), and both refuse when their tool is not installed, printing the
  install command instead of guessing.
- **Root guard.** Non-root runs refuse before anything is read or changed.
- **SSH first, enforcement last.** On UFW hosts the SSH rule is added before any
  other change and UFW itself is enabled as the final step. On firewalld hosts all
  changes are made in the permanent configuration and only take effect at the
  final reload, with the stock ssh service replaced by a LAN-scoped rule in the
  same transaction.
- **Self-verifying.** After applying, each script reads the live rule listing back
  and fails loudly if any expected rule is missing.
- **Idempotent.** Running a script twice changes nothing the second time.
- **--check mode.** Every script accepts --check, which prints each command it
  would run and changes nothing. Run it first on the host and read the list.

## Testing

Each script passed a 13-leg behavioral battery in this sandbox before delivery
(104 assertions across the eight scripts, zero failures): syntax and ShellCheck
clean; --check output matched the expected command list exactly and mutated
nothing; wrong-host, wrong-OS-family, missing-tool, and non-root runs all refused
with zero mutations; a full apply against a stateful stub firewall (whose listings
flood hundreds of filler rules) landed exactly the adjudicated rule set; a second
apply was a no-op; an unknown argument was rejected. The stubs model UFW and
firewall-cmd state (including already-present rules and NOT_ENABLED removals), so
the rule sets were verified as state, not just as command text. What the sandbox
cannot prove is the live netfilter behavior on the real hosts; that is what the
second-host check in the walkthrough is for.

Re-run 2026-11-19: the original harness did not survive, so the battery was
rebuilt with the same stub semantics and the same 13 legs per script, with the
expected command lists derived from homelab-master-consolidated v1.11's
Firewall Configuration section. Result: 104 of 104 legs pass, zero failures.

Re-run 2026-12-03: the battery was rebuilt a third time — and kept with
the homelab's records — with the expected sets derived from this guide's rules tables and the legs
extended to the repo's firewall scripts (fleet_firewall.sh, the two per-box
setup scripts, the observability kit's ufw.sh, the three firewall_audit
forms, and the playbook/bash mirror checks). Result: 134 of 135 legs pass;
the per-host set passes in full (96 legs plus the mutant control), and the
single failure is the toolkit audit defect recorded in Re-audit 2026-12-03 —
the battery failing exactly where the script is wrong.

## Walkthrough

Work one host at a time, in this order: pi0, pi4, pi2, neo1, pi1, cpu-llm, gpu-llm,
and pi3 last (its script runs after the pi3 rebuild, inside the pi3 combined
runbook's return-to-service phase). Do not start the next host until the current
one passes its checks, per the standing plan for the fleet firewall rollout.

For each host:

1. Copy the script to the host and make it executable.

```
chmod +x pi0_firewall_setup-v1.1.sh
```

1. Take a backup of the current firewall state, so rollback is a restore, not a
   reconstruction. On UFW hosts:

```
sudo cp -a /etc/ufw ~/ufw-backup-2026-11-09
```

   On firewalld hosts:

```
sudo cp -a /etc/firewalld ~/firewalld-backup-2026-11-09
```

1. If the tool is missing, install it (the script will tell you, but doing it
   first is smoother). UFW hosts:

```
sudo apt update
sudo apt install -y ufw
```

   firewalld is part of the Rocky and Nobara base; if a firewalld host reports it
   missing, that fact is worth stopping for.

1. Dry-run on the host and read every line.

```
sudo ./pi0_firewall_setup-v1.1.sh --check
```

1. Apply.

```
sudo ./pi0_firewall_setup-v1.1.sh
```

   The script prints each command as it runs and ends with its own verification
   result. Anything other than the OK line means stop and look before continuing.

1. Verify from a second host (any other LAN machine). Check that the host's real
   services still answer, and that a port which should be closed does not. For
   pi0, from pi1:

```
curl -s http://192.168.0.100/admin/ -o /dev/null -w '%{http_code}\n'
dig @192.168.0.100 pi.hole +short
nc -z 192.168.0.100 3306
```

   A 200 (or a login redirect) from the Pi-hole UI, an answer from dig, and a
   refusal or timeout on 3306 is the expected shape; adapt the three probes to
   each host's service table at the top of this guide (Gitea on pi1:3000,
   Jenkins on pi3:8080 once rebuilt, Grafana on neo1:3002, and so on). Also open
   one fresh SSH session to the host before closing your current one.

1. Record the outcome (tell Charlie, or note it in the daily log) and move to the
   next host.

Rollback, if a host misbehaves: on UFW hosts, `sudo ufw disable` returns the host
to open while you think, and the ~/ufw-backup-2026-11-09 copy restores the prior
rules. On firewalld hosts, restore the zone directory from
~/firewalld-backup-2026-11-09 and `sudo firewall-cmd --reload`, or
`sudo systemctl disable --now firewalld` for the fully-open state.

## Per-host notes

- **pi0 and pi4** carry identical rule sets, as documented; Unbound's 5335 stays
  loopback-only (Pi-hole talks to it locally). Their outbound DNS rules point at
  both DNS hosts, themselves included, exactly as documented. Since script v1.1
  their egress is strict (default deny outgoing): the documented pins plus
  outbound 53 to any authoritative server, which Unbound's pure recursion
  requires (finding F6).
- **pi1** is the only host whose outbound rules were edited beyond the 9100 fix:
  the removed scraper rules were pi1 reaching out to every node's exporter, which
  is neo1's job now.
  Since script v1.1 its egress chain ends in a terminal DROP, like pi3 and
  gpu-llm, so the documented accepts are the whole policy. Before running it,
  confirm Vaultwarden sends no SMTP mail from this host: no mail port is in the
  documented accepts, and any mail flow works today only because nothing has
  dropped it yet. (Answered on the record 2026-11-09: Vaultwarden is not yet
  deployed and has never sent mail, so this pre-run check stands cleared.)
- **pi2** keeps MariaDB's explicit deny, and since script v1.1 its egress is
  strict (default deny outgoing, the documented pins only). When the NanoPi server recipe is later
  applied (the home LLM servers runbook, Phase 5), llama-server will need one more rule, 8080
  from the LAN; that belongs to that runbook's session, not this one.
- **pi3** runs its script after the rebuild. Its MariaDB drop rule has no source
  restriction in the doc (a drop for everyone), and the script keeps it that way.
- **neo1** keeps Alertmanager (9093) and Blackbox Exporter (9115) loopback-only,
  as deployed; nothing in the script opens them.
- **cpu-llm and gpu-llm** are the two LLM nodes from the master table; their
  scripts are in this set because the doc carries full configurations for them.
  gpu-llm's egress was strict as documented; cpu-llm's went strict in script
  v1.1 (default deny outgoing, documented pins only), closing the gap between
  the two nodes.
  gpu-llm's 11434 is the Ollama API: LAN-scoped here, as documented. If Ollama
  should only serve the Open WebUI on the same box, that is a future tightening,
  not this pass.

## The scripts

The eight scripts live in this repository, in `scripts/network/`:

| Host | Script |
| --- | --- |
| pi0 | `pi0_firewall_setup-v1.1.sh` |
| pi1 | `pi1_firewall_setup-v1.1.sh` |
| pi2 | `pi2_firewall_setup-v1.1.sh` |
| pi3 | `pi3_firewall_setup-v1.0.sh` |
| pi4 | `pi4_firewall_setup-v1.1.sh` |
| neo1 | `neo1_firewall_setup-v1.0.sh` |
| cpu-llm | `cpu_llm_firewall_setup-v1.1.sh` |
| gpu-llm | `gpu_llm_firewall_setup-v1.0.sh` |
