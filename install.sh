#!/usr/bin/env bash
# Maktab Suite one-command installer.
#
# On a fresh Ubuntu/Debian server (as root):
#   curl -fsSL https://raw.githubusercontent.com/Tariq-AlNuaimi/maktab-suite/main/install.sh -o install.sh
#   sudo bash install.sh
#
# It asks three questions (domain, email, which apps), then installs Docker,
# opens the firewall, checks DNS, generates every secret, starts the apps,
# waits until they answer, and prints where to sign in. Run it again at any
# time to update. Everything can also be given as options (for cloud-init):
#
#   --domain example.om       your domain (its A and *.A records point here)
#   --email you@example.om    administrator / certificate email
#   --bundles office,comms    office comms productivity business creative dev ai | all
#   --password '...'          password of the single sign-on admin (default: generated)
#   --name 'My Office'        suite name shown in the portal and sign-in pages
#   --dir /opt/maktab-suite   where to install (default)
#   --local                   try it on this computer at https://maktab.localhost
#   --yes                     never ask; use the options and defaults
#   --no-firewall --no-swap --no-backups --no-dns-wait
set -euo pipefail

REPO_URL="${MAKTAB_REPO:-https://github.com/Tariq-AlNuaimi/maktab-suite.git}"
BRANCH="${MAKTAB_BRANCH:-main}"
INSTALL_DIR="/opt/maktab-suite"
DOMAIN="" EMAIL="" BUNDLES="" PASSWORD="" SUITE_NAME_OPT=""
LOCAL=0 YES=0 FIREWALL=1 SWAP=1 BACKUPS=1 DNS_WAIT=1
DNS_TIMEOUT="${MAKTAB_DNS_TIMEOUT:-1800}"
ORIG_ARGS=("$@")

# ---------- output ----------
if [ -t 1 ]; then B=$'\e[1m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' N=$'\e[0m'; else B="" G="" Y="" R="" N=""; fi
step() { printf '\n%s==> %s%s\n' "$B" "$*" "$N"; }
ok()   { printf '%s  ✓ %s%s\n' "$G" "$*" "$N"; }
warn() { printf '%s  ! %s%s\n' "$Y" "$*" "$N"; }
die()  { printf '%s  ✗ %s%s\n' "$R" "$*" "$N" >&2; exit 1; }

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0; }

# ---------- versions ----------
# Servers follow the latest release (a vX.Y.Z tag) unless MAKTAB_CHANNEL says
# otherwise: stable (default), main (every commit; for testing), hold (never move).
# A release is only installed if its commit passed CI on GitHub, and, once the
# repository lists release signers (.github/release-signers), only if its tag is
# signed by one of them, checked against the list the server already has.
release_tags() { # in a git checkout with tags fetched, oldest first
  git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V || true
}
latest_tag() { release_tags | tail -n 1; }
next_tag() { # the release after the newest one this checkout contains (none: the latest)
  local cur
  cur="$(git tag -l 'v*' --merged HEAD | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
  if [ -z "$cur" ]; then latest_tag; return; fi
  release_tags | awk -v c="$cur" 'found { print; exit } $0 == c { found = 1 }'
}
major_of() { # <setting> <image>: the major version that matters for upgrades, or ""
  case "$1" in
    POSTGRES_IMAGE) printf '%s' "$2" | sed -n 's/.*-pg\([0-9][0-9]*\).*/\1/p' ;;
    NEXTCLOUD_IMAGE|ODOO_IMAGE) printf '%s' "${2##*:}" | sed -n 's/^\([0-9][0-9]*\).*/\1/p' ;;
  esac
}
version_jumps() { # app versions this update would move further than the app can go by itself
  local k cur new_v old_v a b prev_example
  prev_example="$(git show "$MAKTAB_PREV_REF:.env.example" 2>/dev/null || true)"
  for k in POSTGRES_IMAGE NEXTCLOUD_IMAGE ODOO_IMAGE; do
    cur="$(envget "$k")"
    new_v="$(sed -n "s/^$k=//p" .env.example | tail -n 1)"
    old_v="$(printf '%s\n' "$prev_example" | sed -n "s/^$k=//p" | tail -n 1)"
    # only versions this update moves (yours stay as they are)
    [ -n "$cur" ] && [ -n "$new_v" ] && [ "$cur" = "$old_v" ] || continue
    a="$(major_of "$k" "$cur")"; b="$(major_of "$k" "$new_v")"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" != "$b" ] || continue
    case "$k" in
      POSTGRES_IMAGE) printf '\n  - PostgreSQL %s -> %s needs a database dump and restore' "$a" "$b" ;;
      ODOO_IMAGE) printf '\n  - Odoo %s -> %s needs its database migrated (OpenUpgrade)' "$a" "$b" ;;
      NEXTCLOUD_IMAGE) [ "$b" -eq $((a + 1)) ] || printf '\n  - Nextcloud %s -> %s skips a major version (it moves one at a time)' "$a" "$b" ;;
    esac
  done
}
github_repo() { printf '%s' "$REPO_URL" | sed -n 's#^https://github.com/\([^/]*/[^/.]*\)\(\.git\)\{0,1\}$#\1#p'; }
ci_passed() { # <commit>: every CI check on GitHub finished successfully
  local repo json conclusions
  repo="$(github_repo)"; [ -n "$repo" ] || return 0   # not on GitHub: nothing to ask
  local auth=()   # GITHUB_TOKEN (any read-only token): past the anonymous limit of 60 an hour
  [ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  json="$(curl -fsS -m 20 -H 'Accept: application/vnd.github+json' "${auth[@]}" \
    "https://api.github.com/repos/$repo/commits/$1/check-runs?per_page=100")" || return 1
  conclusions="$(grep -o '"conclusion": *"[a-z_]*"' <<<"$json" | sed 's/.*"\([a-z_]*\)"$/\1/' | sort -u)"
  grep -qE '"status": *"(queued|in_progress|pending|waiting|requested)"' <<<"$json" && return 1
  [ -n "$conclusions" ] && ! printf '%s\n' "$conclusions" | grep -qvE '^(success|skipped|neutral)$'
}
signature_ok() { # <tag> <allowed-signers file, or "">
  [ -n "$2" ] || return 0
  git -c gpg.format=ssh -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile="$2" verify-tag "$1" >/dev/null 2>&1
}
use_release() { # <dir> <channel> <signers file> [step]: check out the release to run
  # A first install takes the latest release; an update ("step") takes the next
  # one, so no release's upgrade steps are skipped (it then carries on to the next).
  local tag sha
  case "$2" in hold) return 0 ;; main) git -C "$1" checkout -q main && git -C "$1" pull -q --ff-only; return ;; esac
  git -C "$1" fetch -q --tags --force origin
  if [ -z "$(cd "$1" && latest_tag)" ]; then
    warn "No release has been published yet; following the main branch."
    git -C "$1" checkout -q main && git -C "$1" pull -q --ff-only; return
  fi
  if [ "${4:-}" = step ]; then tag="$(cd "$1" && next_tag)"; else tag="$(cd "$1" && latest_tag)"; fi
  [ -n "$tag" ] || return 0   # already on the latest release
  sha="$(git -C "$1" rev-parse "$tag^{commit}")"
  ci_passed "$sha" || die "Release $tag has not passed CI on GitHub (or GitHub could not be asked: on a shared IP its limit of 60 requests an hour may be used up; run with GITHUB_TOKEN=<a read-only token>); nothing was changed. Try again later."
  (cd "$1" && signature_ok "$tag" "$3") || die "Release $tag is not signed by a release signer known to this server; nothing was changed."
  git -C "$1" -c advice.detachedHead=false checkout -q "$tag"
  ok "Version $tag"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --domain) DOMAIN="${2:-}"; shift 2 ;;
    --email) EMAIL="${2:-}"; shift 2 ;;
    --bundles) BUNDLES="${2:-}"; shift 2 ;;
    --password) PASSWORD="${2:-}"; shift 2 ;;
    --name) SUITE_NAME_OPT="${2:-}"; shift 2 ;;
    --dir) INSTALL_DIR="${2:-}"; shift 2 ;;
    --local) LOCAL=1; shift ;;
    --yes|-y) YES=1; shift ;;
    --no-firewall) FIREWALL=0; shift ;;
    --no-swap) SWAP=0; shift ;;
    --no-backups) BACKUPS=0; shift ;;
    --no-dns-wait) DNS_WAIT=0; shift ;;
    -h|--help) usage ;;
    *) die "Unknown option: $1 (see --help)" ;;
  esac
done

# Refuse the example password from deploy/cloud-init.yaml before touching anything.
case "$PASSWORD" in
  Change-This-Password-1|change-this-password*|Change-This-Password*)
    die "The password is still the example from the instructions. Choose your own (or leave it out to generate one)." ;;
esac

# Questions are read from the terminal even when the script itself is piped in.
TTY=""
if [ "$YES" = 0 ] && (: </dev/tty) 2>/dev/null; then exec 3</dev/tty; TTY=1; fi

ask() { # ask VAR "question" "default"
  local __var=$1 __q=$2 __def=${3:-} __ans=""
  if [ -n "$TTY" ]; then
    if [ -n "$__def" ]; then printf '%s [%s]: ' "$__q" "$__def"; else printf '%s: ' "$__q"; fi
    IFS= read -r __ans <&3 || true
  fi
  printf -v "$__var" '%s' "${__ans:-$__def}"
}

confirm() { # confirm "question" (default yes)
  [ -z "$TTY" ] && return 0
  local a=""; printf '%s [Y/n]: ' "$1"; IFS= read -r a <&3 || true
  case "$a" in n|N|no|No|NO) return 1 ;; *) return 0 ;; esac
}

# ---------- 0. get the code ----------
INSTALL_DIR_SET=0
for a in "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"; do [ "$a" = --dir ] && INSTALL_DIR_SET=1; done
[ "$LOCAL" = 1 ] && [ "$INSTALL_DIR_SET" = 0 ] && INSTALL_DIR="$HOME/maktab-suite"
SELF_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [ -z "$SELF_DIR" ] || [ ! -f "$SELF_DIR/compose.yaml" ]; then
  step "Downloading Maktab Suite to $INSTALL_DIR"
  if ! command -v git >/dev/null 2>&1; then
    command -v apt-get >/dev/null 2>&1 || die "Please install git first."
    [ "$(id -u)" = 0 ] || die "Install git first, or run as root (sudo bash install.sh)."
    apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git ca-certificates >/dev/null
  fi
  if [ -d "$INSTALL_DIR/.git" ]; then
    # Already installed: hand over to the installed copy, which backs up first,
    # then fetches the new version (so it knows which version to roll back to).
    ok "Found the existing install"
  else
    git clone -q -b "$BRANCH" "$REPO_URL" "$INSTALL_DIR"
    ok "Code ready"
  fi
  exec bash "$INSTALL_DIR/install.sh" "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"
fi
cd "$SELF_DIR"
INSTALL_DIR="$SELF_DIR"

envget() { [ -f .env ] && sed -n "s/^$1=//p" .env | tail -n 1 || true; }
UPDATE=0
[ -f .env ] && UPDATE=1

# A first install runs the latest release, also from a plain clone (cloud-init),
# unless a branch or tag was asked for (MAKTAB_BRANCH) or MAKTAB_CHANNEL is main
# or hold (CI uses hold to test the commit it checked out).
if [ "$UPDATE" = 0 ] && [ -d .git ] && [ -z "${MAKTAB_UPDATED:-}" ] && [ -z "${MAKTAB_BRANCH:-}" ] \
  && [ "${MAKTAB_CHANNEL:-stable}" = stable ] && [ -z "$(git status --porcelain --untracked-files=no)" ]; then
  before="$(git rev-parse HEAD)"
  # a first install trusts the release signers of the copy it was started from
  signers=""
  if [ -f .github/release-signers ]; then signers="$(mktemp)"; cp .github/release-signers "$signers"; fi
  use_release "$SELF_DIR" stable "$signers"
  [ -n "$signers" ] && rm -f "$signers"
  if [ "$(git rev-parse HEAD)" != "$before" ]; then
    MAKTAB_UPDATED=1 exec bash "$SELF_DIR/install.sh" "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"
  fi
fi

# An update fetches the new version FIRST and re-runs its own installer, so new
# settings, secrets and fixes from that version apply to that version's code.
if [ "$UPDATE" = 1 ] && [ -z "${MAKTAB_UPDATED:-}" ]; then
  step "Updating Maktab Suite"
  # One backup or update at a time; the lock is held until this update (and the
  # new version's installer it hands over to) has finished.
  exec 9>>.maktab.lock
  if ! flock -n 9; then
    echo "   waiting for a backup or update that is running now..."
    flock -w 10800 9 || die "Another backup or update has been running for 3 hours; try again later."
  fi
  { : > .maktab.lock; echo "update $(date +%s)"; } >&9
  export MAKTAB_LOCKED=1
  # No update without a backup to roll back to (README.md, "Rolling back an update").
  pre_backup=""
  if [ "${MAKTAB_SKIP_BACKUP:-}" = 1 ]; then
    warn "Updating WITHOUT a backup (MAKTAB_SKIP_BACKUP=1): there is nothing to roll back to."
  elif [ -z "$(docker compose ps -q postgres 2>/dev/null)" ]; then
    die "The suite is not running, so no backup can be taken before the update. Start it (docker compose up -d) and run this again, or run it with MAKTAB_SKIP_BACKUP=1 to update without a backup."
  else
    pre_backup="./backups/before-update-$(date +%Y%m%d-%H%M%S)"
    log="$(mktemp)"
    if ./scripts/backup.sh "$pre_backup" >"$log" 2>&1; then ok "Backup taken before the update: $pre_backup"
    else tail -n 5 "$log" >&2; die "The backup before the update failed; nothing was changed. See: ./scripts/backup.sh"; fi
    rm -f "$log"
  fi
  prev="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
  # MAKTAB_CHANNEL given on the command line wins over .env, as on a first install
  channel="${MAKTAB_CHANNEL:-$(envget MAKTAB_CHANNEL)}"; channel="${channel:-stable}"
  if [ ! -d .git ]; then
    warn "This folder is not a git checkout, so the new version cannot be fetched; re-applying this one."
  elif [ "$channel" = hold ]; then
    warn "MAKTAB_CHANNEL=hold: staying on $(git describe --tags --always 2>/dev/null); re-applying it."
  elif [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ]; then
    warn "This folder has local changes (see: git status), so the new version is not fetched; re-applying this one."
  else
    # the release signers this server already trusts (never the new version's list)
    signers=""
    if [ -f .github/release-signers ]; then signers="$(mktemp)"; cp .github/release-signers "$signers"; fi
    use_release "$SELF_DIR" "$channel" "$signers" step
    [ -n "$signers" ] && rm -f "$signers"
    if [ "$(git rev-parse HEAD)" = "$prev" ]; then ok "Already the latest version"; else ok "Code updated to $(git describe --tags --always)"; fi
  fi
  MAKTAB_UPDATED=1 MAKTAB_PREV_REF="$prev" MAKTAB_PRE_BACKUP="$pre_backup" \
    exec bash "$SELF_DIR/install.sh" "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"
fi
# A failed update says how to go back to the version before it.
rollback_hint() {
  if [ -n "${MAKTAB_PRE_BACKUP:-}" ] && [ -n "${MAKTAB_PREV_REF:-}" ] && [ "$MAKTAB_PREV_REF" != unknown ]; then
    echo "  To go back to the version before this update:" >&2
    echo "    cd $SELF_DIR && cp scripts/restore.sh /tmp/maktab-restore.sh && git checkout $MAKTAB_PREV_REF \\" >&2
    echo "      && sudo MAKTAB_DIR=$SELF_DIR bash /tmp/maktab-restore.sh --with-settings $MAKTAB_PRE_BACKUP" >&2
    echo "  then set MAKTAB_CHANNEL=hold in .env so the next run does not update again." >&2
  fi
}
if [ -n "${MAKTAB_UPDATED:-}" ]; then
  on_update_exit() {
    local rc=$?
    if [ "$rc" -ne 0 ]; then echo "  The update did not finish (exit $rc)." >&2; rollback_hint; fi
  }
  trap on_update_exit EXIT
fi
# an existing laptop install stays a laptop install
case "$(envget DOMAIN)" in *.localhost) LOCAL=1 ;; esac

OS="$(uname -s)"
if [ "$LOCAL" = 0 ]; then
  [ "$OS" = Linux ] || die "Server installs need Linux. To try it on this computer, add --local."
  [ "$(id -u)" = 0 ] || die "Run as root: sudo bash install.sh"
fi

# ---------- 1. questions ----------
PRESETS=(
  "office|Office: drive, docs, PDF, diagrams|4"
  "office,comms|Office + communication: mail, chat, video, e-signature|8"
  "office,comms,productivity,business|Business: + tasks, wiki, surveys, ERP, help desk|12"
  "office,comms,productivity,business,creative,dev|Everything except AI|16"
  "all|Everything, including the private AI assistant|32"
)

need_gb() { # rough RAM in GB for a bundle list
  local b=",$1," gb=2
  case "$b" in *,all,*) echo 32; return ;; esac
  case "$b" in *,office,*) gb=$((gb + 4)) ;; esac
  case "$b" in *,comms,*) gb=$((gb + 3)) ;; esac
  case "$b" in *,productivity,*) gb=$((gb + 1)) ;; esac
  case "$b" in *,business,*) gb=$((gb + 3)) ;; esac
  case "$b" in *,creative,*) gb=$((gb + 2)) ;; esac
  case "$b" in *,dev,*) gb=$((gb + 1)) ;; esac
  case "$b" in *,ai,*) gb=$((gb + 6)) ;; esac
  echo "$gb"
}

if [ "$UPDATE" = 1 ]; then
  step "Existing installation found: updating it"
  DOMAIN="${DOMAIN:-$(envget DOMAIN)}"
  EMAIL="${EMAIL:-$(envget ADMIN_EMAIL)}"
  BUNDLES="${BUNDLES:-$(envget COMPOSE_PROFILES)}"
else
  step "Welcome to Maktab Suite / أهلاً بك في مكتب"
  if [ "$LOCAL" = 1 ]; then
    [ -n "$DOMAIN" ] && [ "$DOMAIN" != maktab.localhost ] && warn "--local always uses maktab.localhost; ignoring --domain $DOMAIN"
    DOMAIN="maktab.localhost"
    EMAIL="${EMAIL:-admin@maktab.localhost}"
  else
    [ -n "$DOMAIN" ] || ask DOMAIN "Your domain, for example example.om"
    [ -n "$EMAIL" ] || ask EMAIL "Administrator email (for certificates and the first admin)"
  fi
  if [ -z "$BUNDLES" ]; then
    if [ -n "$TTY" ]; then
      echo "Which apps do you want?"
      for i in "${!PRESETS[@]}"; do
        IFS='|' read -r _ label gb <<<"${PRESETS[$i]}"
        printf '  %d) %s  (about %s GB RAM)\n' $((i + 1)) "$label" "$gb"
      done
      choice=""
      ask choice "Choose 1-5, or type bundle names" "$([ "$LOCAL" = 1 ] && echo 1 || echo 3)"
      case "$choice" in
        [1-5]) BUNDLES="${PRESETS[$((choice - 1))]%%|*}" ;;
        *) BUNDLES="$choice" ;;
      esac
    else
      BUNDLES=$([ "$LOCAL" = 1 ] && echo office || echo office,comms,productivity,business)
    fi
  fi
fi

DOMAIN="$(printf '%s' "$DOMAIN" | tr '[:upper:]' '[:lower:]' | sed 's#^https\{0,1\}://##; s#/.*$##; s/^\*\.//')"
BUNDLES="$(printf '%s' "$BUNDLES" | tr -d ' ')"
[[ "$DOMAIN" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "That domain doesn't look right: '$DOMAIN'"
[[ "$EMAIL" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || die "That email doesn't look right: '$EMAIL'"
for b in ${BUNDLES//,/ }; do
  case "$b" in office|comms|productivity|business|creative|dev|ai|all) ;; *) die "Unknown bundle '$b'. Use: office comms productivity business creative dev ai all" ;; esac
done

PW_RE='^[A-Za-z0-9._~@%+=:,-]{12,64}$'
GENERATED_PW=0
if [ "$UPDATE" = 0 ]; then
  if [ -z "$PASSWORD" ] && [ -n "$TTY" ]; then
    echo "Choose one administrator password for all apps (12+ characters: letters, numbers, . _ - @ % + = : , ~)."
    printf 'Press Enter to generate a strong one: '
    IFS= read -rs PASSWORD <&3 || true; echo
  fi
  if [ -z "$PASSWORD" ]; then
    PASSWORD="$(openssl rand -base64 30 | tr -dc 'A-Za-z0-9' | head -c 20)"
    GENERATED_PW=1
  fi
  [[ "$PASSWORD" =~ $PW_RE ]] || die "The password must be 12-64 characters of letters, numbers and . _ - @ % + = : , ~"
fi
# Where to be told when an app, the disk, the certificate or a backup fails
# (scripts/check.sh, every 5 minutes): a monitor such as healthchecks.io.
MONITOR_URL="${MONITOR_URL:-}"
if [ "$UPDATE" = 0 ] && [ "$LOCAL" = 0 ] && [ -z "$MONITOR_URL" ] && [ -n "$TTY" ]; then
  echo "To be e-mailed when something breaks, create a free check (period 5 minutes) at"
  echo "https://healthchecks.io or a similar monitor and paste its ping URL."
  ask MONITOR_URL "Monitoring URL (Enter to skip)"
fi
[ -z "$MONITOR_URL" ] || [[ "$MONITOR_URL" =~ ^https?://[^[:space:]]+$ ]] || die "That monitoring URL doesn't look right: '$MONITOR_URL'"

NEED=$(need_gb "$BUNDLES")
echo
echo "  Domain:   $DOMAIN"
echo "  Email:    $EMAIL"
echo "  Apps:     $BUNDLES  (needs about $NEED GB RAM)"
[ "$UPDATE" = 1 ] || confirm "Install now?" || die "Cancelled."

# ---------- 2. server preparation ----------
mem_gb() {
  if [ "$OS" = Linux ]; then awk '/MemTotal/{printf "%d", ($2/1048576)+0.5}' /proc/meminfo
  else echo $(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 )); fi
}

if [ "$LOCAL" = 0 ]; then
  step "Preparing the server"
  export DEBIAN_FRONTEND=noninteractive
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq
    apt-get install -y -qq ca-certificates curl git gnupg jq openssl python3 ufw cron unattended-upgrades >/dev/null
    ok "System packages"
  else
    warn "Not a Debian/Ubuntu server: make sure curl, git, openssl and Docker are installed."
  fi

  # Rotate container logs: without this they grow until the disk is full.
  rotated=0
  if [ ! -f /etc/docker/daemon.json ]; then
    mkdir -p /etc/docker
    printf '%s\n' '{ "log-driver": "json-file", "log-opts": { "max-size": "20m", "max-file": "5" } }' > /etc/docker/daemon.json
    rotated=1
  elif command -v python3 >/dev/null 2>&1 && ! grep -q '"log-opts"' /etc/docker/daemon.json; then
    # add the limits to the existing file, unless it chose another log driver
    if python3 - /etc/docker/daemon.json <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as f:
    cfg = json.load(f)
if cfg.get("log-driver", "json-file") not in ("json-file", "local"):
    sys.exit(1)
cfg.setdefault("log-driver", "json-file")
cfg["log-opts"] = {"max-size": "20m", "max-file": "5"}
with open(path, "w") as f:
    json.dump(cfg, f, indent=2)
PY
    then rotated=1; fi
  fi
  if [ "$rotated" = 1 ]; then
    if systemctl is-active --quiet docker 2>/dev/null; then systemctl restart docker; fi
    ok "Container logs are rotated (20 MB x 5 per app)"
  fi

  if ! docker compose version >/dev/null 2>&1; then
    tmp="$(mktemp)"
    curl -fsSL https://get.docker.com -o "$tmp"   # Docker's official installer
    sh "$tmp" >/dev/null
    rm -f "$tmp"
    systemctl enable --now docker >/dev/null 2>&1 || true
  fi
  docker compose version >/dev/null 2>&1 || die "Docker did not install correctly."
  ok "Docker $(docker version --format '{{.Server.Version}}' 2>/dev/null)"

  RAM=$(mem_gb)
  if [ "$RAM" -lt "$NEED" ]; then
    warn "This server has $RAM GB RAM; these apps want about $NEED GB."
    SWAPPED=$(awk '/SwapTotal/{printf "%d", $2/1048576}' /proc/meminfo)
    if [ "$SWAP" = 1 ] && [ "$SWAPPED" -lt 2 ] && [ ! -f /swapfile ]; then
      SZ=$(( NEED - RAM )); [ "$SZ" -lt 2 ] && SZ=2; [ "$SZ" -gt 16 ] && SZ=16
      FREE=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
      if [ "$FREE" -gt $((SZ + 20)) ]; then
        fallocate -l "${SZ}G" /swapfile && chmod 600 /swapfile && mkswap -q /swapfile && swapon /swapfile
        grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
        ok "Added ${SZ} GB of swap so the apps can start (a bigger server will be faster)"
      fi
    fi
  else
    ok "Memory: $RAM GB"
  fi

  if [ "$FIREWALL" = 1 ] && command -v ufw >/dev/null 2>&1; then
    for p in $(sshd -T 2>/dev/null | awk '/^port /{print $2}') 22; do ufw allow "$p/tcp" >/dev/null; done
    ufw allow 80,443/tcp >/dev/null
    case ",$BUNDLES," in *,comms,*|*,all,*) ufw allow 25,465,587,993,4190/tcp >/dev/null; ufw allow 10000/udp >/dev/null ;; esac
    case ",$BUNDLES," in *,dev,*|*,all,*) ufw allow 2222/tcp >/dev/null ;; esac
    ufw --force enable >/dev/null
    ok "Firewall open for SSH, web$(case ",$BUNDLES," in *,comms,*|*,all,*) echo ", mail, video" ;; esac)"
    warn "If your provider has its own firewall, open the same ports there."
  fi
else
  step "Checking this computer"
  docker compose version >/dev/null 2>&1 || die "Install Docker Desktop first (https://docs.docker.com/get-docker/), start it, then run this again."
  ok "Docker is running"
  RAM=$(mem_gb)
  [ "$RAM" -ge "$NEED" ] || warn "This computer has $RAM GB RAM; these apps want about $NEED GB. Start with fewer apps if it gets slow."
fi

# ---------- 3. DNS ----------
PUBLIC_IP=127.0.0.1
resolve() { getent ahostsv4 "$1" 2>/dev/null | awk 'NR==1{print $1}'; }
if [ "$LOCAL" = 0 ]; then
  step "Checking your domain"
  PUBLIC_IP="$(curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null || hostname -I | awk '{print $1}')"
  ok "This server's public IP is $PUBLIC_IP"
  dns_ok() { [ "$(resolve "$DOMAIN")" = "$PUBLIC_IP" ] && [ "$(resolve "maktab-check.$DOMAIN")" = "$PUBLIC_IP" ]; }
  if ! dns_ok; then
    warn "$DOMAIN does not point to this server yet. At your domain provider, add:"
    echo "      A   $DOMAIN      ->  $PUBLIC_IP"
    echo "      A   *.$DOMAIN    ->  $PUBLIC_IP"
    case ",$BUNDLES," in *,comms,*|*,all,*)
      echo "      MX  $DOMAIN      ->  10 mail.$DOMAIN"
      echo "      TXT $DOMAIN      ->  v=spf1 mx -all" ;; esac
    if [ "$DNS_WAIT" = 1 ]; then
      echo "  Waiting for DNS (checking every 30 seconds; up to $((DNS_TIMEOUT / 60)) minutes)..."
      waited=0
      until dns_ok; do
        [ "$waited" -ge "$DNS_TIMEOUT" ] && { warn "Still not pointing here; continuing. Certificates will be issued once DNS is right."; break; }
        sleep 30; waited=$((waited + 30))
      done
    fi
  fi
  dns_ok && ok "$DOMAIN and *.$DOMAIN point to this server"
fi

# ---------- 4. settings (.env) ----------
step "Writing settings"
set_env() { # set_env KEY VALUE  (replaces the line, or appends it)
  local k=$1 v=$2 tmp
  tmp="$(mktemp "$INSTALL_DIR/.env.XXXXXX")"
  K="$k" V="$v" awk 'BEGIN{k=ENVIRON["K"]; v=ENVIRON["V"]; done=0}
    index($0, k "=") == 1 { print k "=" v; done=1; next } { print }
    END { if (!done) print k "=" v }' .env > "$tmp"
  cat "$tmp" > .env && rm -f "$tmp"
}
gen() { openssl rand -hex 24; }

umask 077
if [ "$UPDATE" = 0 ]; then
  ./scripts/init-env.sh >/dev/null
  # Your password is for the single sign-on admin. Each app's own (rarely used)
  # admin account keeps its separate random password, listed in credentials.txt,
  # so one leaked app password does not open every app.
  set_env AUTHENTIK_BOOTSTRAP_PASSWORD "$PASSWORD"
  set_env ACME_EMAIL "$EMAIL"
  ok "Generated a fresh secret for every app"
else
  # Some apps cannot jump versions by themselves: refuse before anything changes.
  if [ -n "${MAKTAB_PREV_REF:-}" ]; then
    jumps="$(version_jumps)"
    if [ -n "$jumps" ]; then
      git checkout -q "$MAKTAB_PREV_REF"
      trap - EXIT
      die "This update cannot be applied automatically, so nothing was changed:$jumps
  See docs/DEPLOY.md, section 9 (Updates), for the manual steps."
    fi
  fi
  # add settings introduced by newer versions, with fresh secrets where needed
  added=0
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    k="${line%%=*}"
    grep -q "^$k=" .env && continue
    v="${line#*=}"; [ "$v" = "__GENERATE__" ] && v="$(gen)"
    set_env "$k" "$v"; added=$((added + 1))
  done < .env.example
  [ "$added" -gt 0 ] && ok "Added $added new setting(s) from this version"
  # Image versions move to this release's defaults, except ones you changed:
  # a version that differs from the previous release's default is yours and stays.
  prev_example=""
  [ -n "${MAKTAB_PREV_REF:-}" ] && prev_example="$(git show "$MAKTAB_PREV_REF:.env.example" 2>/dev/null || true)"
  kept=""
  while IFS= read -r line; do
    k="${line%%=*}" new_v="${line#*=}"
    cur="$(envget "$k")"
    old_v="$(printf '%s\n' "$prev_example" | sed -n "s/^$k=//p" | tail -n 1)"
    if [ -z "$cur" ] || [ "$cur" = "$old_v" ]; then set_env "$k" "$new_v"
    elif [ "$cur" != "$new_v" ]; then kept="$kept $k"; fi
  done < <(grep -E '^[A-Z_]+_(IMAGE|TAG)=' .env.example)
  [ -n "$kept" ] && warn "Kept your own image versions for:$kept"
fi
set_env DOMAIN "$DOMAIN"
set_env PUBLIC_IP "$PUBLIC_IP"
set_env ADMIN_EMAIL "$EMAIL"
set_env COMPOSE_PROFILES "$BUNDLES"
if [ -n "$MONITOR_URL" ]; then set_env MONITOR_URL "$MONITOR_URL"; fi
[ -n "$SUITE_NAME_OPT" ] && set_env SUITE_NAME "$SUITE_NAME_OPT"
umask 022
ok "Settings saved in $INSTALL_DIR/.env (keep a private copy of this file)"

# ---------- 5. add-ons ----------
case ",$BUNDLES," in *,business,*|*,all,*)
  step "Fetching Odoo add-ons (payroll, school, contracts, field service)"
  if ./scripts/odoo-addons.sh >/dev/null; then ok "Add-ons ready (install them from Odoo's Apps screen)"
  else warn "Could not fetch the Odoo add-ons; the suite works without them. Retry: ./scripts/odoo-addons.sh"; fi ;;
esac

# ---------- 6. start ----------
step "Downloading and starting the apps (the first time takes 5-20 minutes)"
old_images=""; [ "$UPDATE" = 1 ] && old_images="$(docker compose images -q 2>/dev/null | sort -u || true)"
docker compose pull -q || warn "Some downloads failed; starting with what is already here."
# Stalwart 1.x keeps its mail and settings in /var/lib/stalwart and /etc/stalwart;
# installs before December 2026 mounted the suite's volume elsewhere, so they sit in
# unnamed volumes that backups miss. Move them into the named ones once.
if [ "$UPDATE" = 1 ]; then
  sw="$(docker compose ps -aq stalwart 2>/dev/null || true)"
  if [ -n "$sw" ] && ! docker inspect -f '{{range .Mounts}}{{.Destination}} {{end}}' "$sw" | grep -q '/opt/stalwart'; then sw=""; fi
  if [ -n "$sw" ]; then
    docker stop "$sw" >/dev/null 2>&1 || true
    docker volume create --label com.docker.compose.project=maktab \
      --label com.docker.compose.volume=stalwart-config maktab_stalwart-config >/dev/null
    docker run --rm --volumes-from "$sw" -v maktab_stalwart-config:/new-etc "$(envget ALPINE_IMAGE)" sh -c '
      set -e
      # /opt/stalwart (the named volume) is unused by 1.x; it becomes /var/lib/stalwart
      cp -a /var/lib/stalwart/. /opt/stalwart/
      cp -a /etc/stalwart/. /new-etc/
      # Stalwart 1.x runs as user 2000, not root
      chown -R 2000:2000 /opt/stalwart /new-etc'
    ok "Moved the mail server's data into the backed-up volumes"
  fi
fi
# A brand-new volume shared by two containers can race on first start; retry.
# On an update, restart every app: settings files mounted into an app are only read
# when it starts. (Data stays in the volumes.)
recreate=""; [ "$UPDATE" = 1 ] && recreate="--force-recreate"
started=0
for attempt in 1 2 3; do
  if docker compose up -d --remove-orphans $recreate; then started=1; break; fi
  warn "Start attempt $attempt did not finish; retrying in 10 seconds"
  sleep 10
done
[ "$started" = 1 ] || die "The apps did not start. See: docker compose ps, docker compose logs"
ok "Apps started"

step "Waiting for the apps to answer"
probe() { curl -sk -o /dev/null -w '%{http_code}' --max-time 10 --resolve "$1:443:127.0.0.1" "https://$1$2" 2>/dev/null || true; }
wait_for() { # wait_for host path label
  local i=0 code
  while [ $i -lt 120 ]; do
    code=$(probe "$1" "$2")
    case "$code" in 2??|3??) ok "$3"; return 0 ;; esac
    sleep 5; i=$((i + 1))
  done
  warn "$3 is not answering yet (it may still be starting)"; return 1
}
wait_for "$DOMAIN" "/" "Portal is up" || true
wait_for "auth.$DOMAIN" "/-/health/live/" "Sign-in service is up" || true
# Apply the suite's sign-in settings now rather than at the next scheduled check.
for _ in 1 2 3 4 5 6; do
  if docker compose exec -T authentik-worker ak apply_blueprint /blueprints/custom/maktab.yaml >/dev/null 2>&1; then
    ok "Sign-in settings applied"; break
  fi
  sleep 10
done
# Give the first admin a Maktab name (only while it still has Authentik's default name).
docker compose exec -T authentik-worker ak shell -c "from authentik.core.models import User; User.objects.filter(username='akadmin', name='authentik Default Admin').update(name='مدير مكتب')" >/dev/null 2>&1 || true
# Health gate: every app must be running (and healthy, where it has a health
# check); one-time setup jobs must have finished without error.
# (only the apps of the bundles switched on; stopped leftovers of others don't count)
unhealthy() {
  local active
  active="$(docker compose config --services 2>/dev/null | tr '\n' ' ')"
  docker compose ps -a --format '{{.Service}}|{{.State}}|{{.Health}}|{{.ExitCode}}' 2>/dev/null |
    awk -F'|' -v active=" $active" 'index(active, " " $1 " ") &&
      ($3=="unhealthy" || $3=="starting" || $2=="restarting" || $2=="created" || ($2=="exited" && $4!="0")) {print $1}' |
    sort -u | tr '\n' ' '
}
bad="$(unhealthy)"
for _ in $(seq 1 60); do [ -z "$bad" ] && break; sleep 5; bad="$(unhealthy)"; done
if [ -z "$bad" ]; then
  ok "Every app is running"
  if [ -n "$old_images" ]; then
    # images replaced by this update (rollback downloads them again if needed)
    comm -23 <(printf '%s\n' "$old_images") <(docker compose images -q 2>/dev/null | sort -u) |
      xargs -r docker rmi >/dev/null 2>&1 || true
  fi
elif [ -n "${MAKTAB_UPDATED:-}" ] && [ -n "${MAKTAB_PRE_BACKUP:-}" ]; then
  warn "After the update these apps are not healthy: $bad (see: docker compose logs <name>)"
  # Roll back unless told not to (MAKTAB_AUTO_ROLLBACK=0); at a terminal, ask first.
  rb="${MAKTAB_AUTO_ROLLBACK:-}"
  if [ -z "$rb" ]; then rb=1; [ -n "$TTY" ] && { confirm "Roll back to the version before the update now?" || rb=0; }; fi
  if [ "$rb" = 1 ]; then
    step "Rolling back to the version before the update"
    # this version's restore.sh reads the backup it just made, whatever the old one knew
    newest_restore="$(mktemp)"; cp scripts/restore.sh "$newest_restore"
    git checkout -q "$MAKTAB_PREV_REF"
    MAKTAB_DIR="$PWD" MAKTAB_RESTORE_YES=1 bash "$newest_restore" --with-settings "$MAKTAB_PRE_BACKUP"
    rm -f "$newest_restore"
    # stay on this version until told otherwise
    if grep -q '^MAKTAB_CHANNEL=' .env; then sed -i 's/^MAKTAB_CHANNEL=.*/MAKTAB_CHANNEL=hold/' .env
    else echo 'MAKTAB_CHANNEL=hold' >> .env; fi
    trap - EXIT
    die "Rolled back to $(git describe --tags --always) with the backup taken before the update, and set MAKTAB_CHANNEL=hold in .env. When a fixed release is out, set it back to stable and run this again."
  fi
  die "Update finished with unhealthy apps: $bad"
else
  warn "Still starting or having trouble: $bad (check with: docker compose logs <name>)"
fi

if [ "$LOCAL" = 0 ]; then
  if curl -fsS -o /dev/null --max-time 10 "https://$DOMAIN/" 2>/dev/null; then ok "HTTPS certificate is valid"
  else warn "The HTTPS certificate is not ready yet; it is issued automatically once DNS points here."; fi
fi

# ---------- 7. backups + security updates ----------
# Backups are encrypted with this key; it is never part of a backup itself.
NEW_KEY=0
if [ ! -f backup.key ] && command -v gpg >/dev/null 2>&1; then
  (umask 077; openssl rand -base64 48 > backup.key)
  NEW_KEY=1
fi
if [ "$LOCAL" = 0 ] && [ "$BACKUPS" = 1 ] && [ -d /etc/cron.d ]; then
  cat > /etc/cron.d/maktab-backup <<EOF
# Maktab Suite: nightly backup at 02:30; backup.sh keeps the newest BACKUP_KEEP (3, or 7
# without BACKUP_REPOSITORY).
# Set BACKUP_REPOSITORY in $INSTALL_DIR/.env to send each backup off the server;
# scripts/check.sh (below) reports a missed backup to MONITOR_URL.
30 2 * * * root cd $INSTALL_DIR && { date; ./scripts/backup.sh; } >>/var/log/maktab-backup.log 2>&1
EOF
  chmod 644 /etc/cron.d/maktab-backup
  if [ -d /etc/logrotate.d ]; then
    printf '%s\n' '/var/log/maktab-backup.log {' '  monthly' '  rotate 6' '  compress' '  missingok' '  notifempty' '}' \
      > /etc/logrotate.d/maktab-backup
  fi
  ok "Nightly backups to $INSTALL_DIR/backups (the newest 3 are kept, or 7 without BACKUP_REPOSITORY)"
fi
if [ "$LOCAL" = 0 ] && [ -d /etc/cron.d ]; then
  cat > /etc/cron.d/maktab-check <<EOF
# Maktab Suite: every 5 minutes, check apps, disk, certificate and backups, and ping
# MONITOR_URL in $INSTALL_DIR/.env (problems are also logged here).
*/5 * * * * root cd $INSTALL_DIR && ./scripts/check.sh --quiet >>/var/log/maktab-check.log 2>&1
EOF
  chmod 644 /etc/cron.d/maktab-check
  if [ -d /etc/logrotate.d ]; then
    printf '%s\n' '/var/log/maktab-check.log {' '  weekly' '  rotate 8' '  compress' '  missingok' '  notifempty' '}' \
      > /etc/logrotate.d/maktab-check
  fi
  if [ -n "$(envget MONITOR_URL)" ]; then ok "Health checks every 5 minutes, reported to your monitoring URL"
  else warn "Health checks run every 5 minutes, but nobody is told of problems: set MONITOR_URL in .env (see scripts/check.sh)"; fi
fi
if [ "$LOCAL" = 0 ] && command -v unattended-upgrade >/dev/null 2>&1; then
  # Debian/Ubuntu: install security updates every day (the package alone may not).
  if ! apt-config dump 2>/dev/null | grep -q 'APT::Periodic::Unattended-Upgrade "1"'; then
    printf '%s\n' 'APT::Periodic::Update-Package-Lists "1";' 'APT::Periodic::Unattended-Upgrade "1";' \
      > /etc/apt/apt.conf.d/20auto-upgrades
  fi
  # ...and only say so when nothing else switches the daily apt jobs off
  if apt-config dump 2>/dev/null | grep -q 'APT::Periodic::Unattended-Upgrade "1"' \
    && ! apt-config dump 2>/dev/null | grep -q 'APT::Periodic::Enable "0"'; then
    ok "Automatic security updates are on"
  else warn "Could not switch on automatic security updates; see docs/DEPLOY.md, section 9."; fi
fi

# ---------- 8. summary ----------
CRED="$INSTALL_DIR/credentials.txt"
NEW_CRED=0
# also after an interrupted first install, so the password is never lost
if [ ! -f "$CRED" ]; then
  NEW_CRED=1
  [ -n "$PASSWORD" ] || PASSWORD="$(envget AUTHENTIK_BOOTSTRAP_PASSWORD)"
  umask 077
  cat > "$CRED" <<EOF
Maktab Suite: $DOMAIN
Portal:          https://$DOMAIN
Sign in (SSO):   https://auth.$DOMAIN   user: akadmin   password: $PASSWORD
One sign-in opens Drive, Chat, Tasks, Wiki, Design, Code and Business (Odoo).

Each app also has its own admin account with its own password. You rarely need
them. Their sign-in pages open only after the suite sign-in; if that is broken,
set MAKTAB_LOCAL_LOGIN=open in .env, run docker compose up -d, and set it back after.
  Drive (Nextcloud)  https://cloud.$DOMAIN/login?direct=1    admin / $(envget NEXTCLOUD_ADMIN_PASSWORD)
  Business (Odoo)    https://erp.$DOMAIN/web/login?local=1   $(envget ADMIN_EMAIL) / $(envget ODOO_ADMIN_PASSWORD)
  Code (Forgejo)     https://git.$DOMAIN/user/login?local=1  forgejo-admin / $(envget FORGEJO_ADMIN_PASSWORD)
  Mail admin         https://mailadmin.$DOMAIN               admin / $(envget STALWART_ADMIN_PASSWORD)
  Surveys            https://survey.$DOMAIN/admin            admin / $(envget LIMESURVEY_ADMIN_PASSWORD)
  Wiki               https://wiki.$DOMAIN/login?all=1        $(envget ADMIN_EMAIL) / $(envget WIKIJS_ADMIN_PASSWORD)
  Sign (DocuSeal)    https://sign.$DOMAIN                    $(envget ADMIN_EMAIL) / $(envget DOCUSEAL_ADMIN_PASSWORD)
  Help Desk          https://helpdesk.$DOMAIN                $(envget ADMIN_EMAIL) / $(envget CHATWOOT_ADMIN_PASSWORD)
Change the akadmin password after the first sign-in (Settings > Password).
Keep this file private (only root can read it); delete it once the passwords are stored safely.
EOF
  umask 022
fi

step "Done! / تم!"
echo "  Open:      https://$DOMAIN"
echo "  Sign in:   user akadmin"
if [ "$NEW_CRED" = 1 ]; then
  if [ "$GENERATED_PW" = 1 ]; then echo "  Password:  $PASSWORD   (write it down; also saved in $CRED)"
  else echo "  Password:  the one you chose (also saved in $CRED)"; fi
fi
[ "$LOCAL" = 1 ] && echo "  Your browser will warn about the certificate on this computer: accept it."
SUDO="sudo "; [ "$LOCAL" = 1 ] && SUDO=""
case ",$BUNDLES," in *,business,*|*,all,*) echo "  Business:  in https://erp.$DOMAIN, set your company and country (Oman) in Settings." ;; esac
case ",$BUNDLES," in *,comms,*|*,all,*) echo "  Mail:      finish setup at https://mailadmin.$DOMAIN and add the DNS records it shows." ;; esac
echo "  Update later by running this again: ${SUDO}bash $INSTALL_DIR/install.sh"
if [ "$NEW_KEY" = 1 ]; then
  echo "  Backups:   encrypted with $INSTALL_DIR/backup.key. Copy that file somewhere safe OFF"
  echo "             this server now (a password manager): without it no backup can be restored."
fi
if [ "$LOCAL" = 0 ] && [ -z "$(envget BACKUP_REPOSITORY)" ]; then
  warn "Backups stay on this server only: a lost disk loses them too. Set BACKUP_REPOSITORY"
  echo "             in .env to send each one off the server (docs/DEPLOY.md, Off-site backups)."
fi
if [ "$LOCAL" = 0 ] && [ -z "$(envget MONITOR_URL)" ]; then
  warn "Nobody is told when something breaks: set MONITOR_URL in .env (scripts/check.sh)."
fi
if [ -n "${MAKTAB_PRE_BACKUP:-}" ] && [ -n "${MAKTAB_PREV_REF:-}" ] \
  && [ "$MAKTAB_PREV_REF" != "$(git rev-parse HEAD 2>/dev/null)" ]; then
  echo "  Something wrong after this update? Roll back to the version before it:"
  echo "    cd $INSTALL_DIR && git checkout $MAKTAB_PREV_REF && ${SUDO}./scripts/restore.sh --with-settings $MAKTAB_PRE_BACKUP"
  echo "  and set MAKTAB_CHANNEL=hold in .env until a fixed release is out."
fi
# An update moves one release at a time; carry on while a newer one is out.
if [ -n "${MAKTAB_PREV_REF:-}" ] && [ "$MAKTAB_PREV_REF" != "$(git rev-parse HEAD 2>/dev/null)" ] \
  && [ "${MAKTAB_CHANNEL:-$(envget MAKTAB_CHANNEL)}" != hold ] && [ "${MAKTAB_CHANNEL:-$(envget MAKTAB_CHANNEL)}" != main ]; then
  nxt="$(next_tag)"
  if [ -n "$nxt" ]; then
    echo
    ok "Release $nxt is next: updating to it now"
    trap - EXIT
    exec 9>&-
    exec env -u MAKTAB_UPDATED -u MAKTAB_PREV_REF -u MAKTAB_PRE_BACKUP -u MAKTAB_LOCKED \
      bash "$SELF_DIR/install.sh" "${ORIG_ARGS[@]+"${ORIG_ARGS[@]}"}"
  fi
fi
