#!/usr/bin/env bash
# Tests the stable channel of install.sh (use_release) against a local
# repository: which tag a server picks, and that it refuses a tag that is
# unsigned or signed by a key the server does not trust. GitHub's CI check is
# not asked here (the repository is not on GitHub); release.yml covers it.
set -euo pipefail
here="$(cd "$(dirname "$0")/../.." && pwd)"
work="$(mktemp -d)"
trap 'rm -r -f -- "$work"' EXIT

# The functions under test, exactly as install.sh has them.
sed -n '/^# ---------- versions ----------$/,/^while \[ \$# -gt 0 \]; do$/p' "$here/install.sh" | sed '$d' > "$work/versions.sh"
grep -q '^use_release()' "$work/versions.sh"
die() { echo "DIE: $*" >&2; exit 1; }
warn() { echo "WARN: $*" >&2; }
ok() { echo "OK: $*"; }
# shellcheck source=/dev/null
. "$work/versions.sh"

# Ignore the machine's git settings (signing program, default keys).
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=ci GIT_AUTHOR_EMAIL=ci@example.invalid GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@example.invalid
ssh-keygen -q -t ed25519 -N '' -C trusted -f "$work/trusted"
ssh-keygen -q -t ed25519 -N '' -C other -f "$work/other"
printf 'trusted namespaces="git" %s\n' "$(cat "$work/trusted.pub")" > "$work/signers"

git init -q -b main "$work/src"
git -C "$work/src" commit -q --allow-empty -m one
git clone -q --bare "$work/src" "$work/origin.git"
git -C "$work/src" remote add origin "$work/origin.git"
git clone -q "$work/origin.git" "$work/server"
export REPO_URL="$work/origin.git"   # not on GitHub, so ci_passed has nothing to ask
sign() { # <key> <tag>
  git -C "$work/src" -c gpg.format=ssh -c user.signingkey="$work/$1.pub" tag -s "$2" -m "$2"
  git -C "$work/src" push -q origin main "$2"
}
next() { git -C "$work/src" commit -q --allow-empty -m "$1"; git -C "$work/src" push -q origin main; }
at() { [ "$(git -C "$work/server" describe --tags --always)" = "$1" ] || { echo "server is at $(git -C "$work/server" describe --tags --always), expected $1" >&2; exit 1; }; }
refused() { # <what>: use_release must stop without moving the server
  local before; before="$(git -C "$work/server" rev-parse HEAD)"
  if (use_release "$work/server" stable "$work/signers") 2> "$work/err"; then
    echo "FAIL: $1 was installed" >&2; exit 1
  fi
  grep -q 'not signed by a release signer' "$work/err" || { cat "$work/err" >&2; exit 1; }
  [ "$(git -C "$work/server" rev-parse HEAD)" = "$before" ]
  echo "refused: $1"
}

echo "== no release yet: follow main"
next two
use_release "$work/server" stable "$work/signers" 2> "$work/err"
grep -q 'No release has been published yet' "$work/err"
[ "$(git -C "$work/server" rev-parse HEAD)" = "$(git -C "$work/src" rev-parse main)" ]

echo "== a release signed by a trusted key is installed"
sign trusted v1.0.0
next three
use_release "$work/server" stable "$work/signers"
at v1.0.0

echo "== a release candidate is not a release"
sign trusted v1.1.0-rc1
use_release "$work/server" stable "$work/signers"
at v1.0.0

echo "== a newer tag that is not signed is refused"
git -C "$work/src" tag -a v1.0.1 -m v1.0.1 && git -C "$work/src" push -q origin v1.0.1
refused "an unsigned annotated tag"
git -C "$work/src" tag -d v1.0.1 >/dev/null && git -C "$work/src" push -q origin :refs/tags/v1.0.1
git -C "$work/server" tag -d v1.0.1 >/dev/null

echo "== a newer lightweight tag is refused"
git -C "$work/src" tag v1.0.2 && git -C "$work/src" push -q origin v1.0.2
refused "a lightweight tag"
git -C "$work/src" tag -d v1.0.2 >/dev/null && git -C "$work/src" push -q origin :refs/tags/v1.0.2
git -C "$work/server" tag -d v1.0.2 >/dev/null

echo "== a newer tag signed by a key the server does not trust is refused"
sign other v1.0.3
refused "a tag signed by an unknown key"
git -C "$work/src" tag -d v1.0.3 >/dev/null && git -C "$work/src" push -q origin :refs/tags/v1.0.3
git -C "$work/server" tag -d v1.0.3 >/dev/null

echo "== the next signed release is installed, ordered by version not by name"
next four
sign trusted v1.0.10
use_release "$work/server" stable "$work/signers"
at v1.0.10

echo "== hold never moves"
next five
sign trusted v1.0.11
use_release "$work/server" hold "$work/signers"
at v1.0.10

echo "== an update moves one release at a time"
git -C "$work/server" -c advice.detachedHead=false checkout -q v1.0.0
use_release "$work/server" stable "$work/signers" step
at v1.0.10
use_release "$work/server" stable "$work/signers" step
at v1.0.11
use_release "$work/server" stable "$work/signers" step
at v1.0.11
(cd "$work/server" && [ -z "$(next_tag)" ])

echo "== an update refuses a step that is not signed, without moving"
next six
git -C "$work/src" tag -a v1.0.12 -m v1.0.12 && git -C "$work/src" push -q origin v1.0.12
if (use_release "$work/server" stable "$work/signers" step) 2> "$work/err"; then echo "FAIL: unsigned step installed" >&2; exit 1; fi
grep -q 'not signed by a release signer' "$work/err"
at v1.0.11

echo "== app versions that cannot jump by themselves are refused"
envget() { sed -n "s/^$1=//p" "$work/env"; }
mkdir -p "$work/jump" && cd "$work/jump" && git init -q -b main .
printf '%s\n' POSTGRES_IMAGE=pgvector/pgvector:0.8.7-pg17 NEXTCLOUD_IMAGE=nextcloud:32.0.1-apache ODOO_IMAGE=odoo:19.0-20261203 > .env.example
git add .env.example && git commit -q -m old
MAKTAB_PREV_REF="$(git rev-parse HEAD)"; export MAKTAB_PREV_REF
cp .env.example "$work/env"
check_jumps() { # <expected substring or ""> then .env.example lines
  local want="$1"; shift; printf '%s\n' "$@" > .env.example
  got="$(version_jumps)"
  if [ -z "$want" ]; then [ -z "$got" ] || { echo "unexpected: $got" >&2; exit 1; }
  else grep -q "$want" <<<"$got" || { echo "expected '$want', got '$got'" >&2; exit 1; }; fi
}
check_jumps "" POSTGRES_IMAGE=pgvector/pgvector:0.8.8-pg17 NEXTCLOUD_IMAGE=nextcloud:33.0.2-apache ODOO_IMAGE=odoo:19.0-20270101
check_jumps "Nextcloud 32 -> 34" POSTGRES_IMAGE=pgvector/pgvector:0.8.7-pg17 NEXTCLOUD_IMAGE=nextcloud:34.0.0-apache ODOO_IMAGE=odoo:19.0-20261203
check_jumps "PostgreSQL 17 -> 18" POSTGRES_IMAGE=pgvector/pgvector:0.8.7-pg18 NEXTCLOUD_IMAGE=nextcloud:32.0.1-apache ODOO_IMAGE=odoo:19.0-20261203
check_jumps "Odoo 19 -> 20" POSTGRES_IMAGE=pgvector/pgvector:0.8.7-pg17 NEXTCLOUD_IMAGE=nextcloud:32.0.1-apache ODOO_IMAGE=odoo:20.0-20270101
# a version the admin chose is theirs: not checked
sed -i 's/^NEXTCLOUD_IMAGE=.*/NEXTCLOUD_IMAGE=nextcloud:31.0.0-apache/' "$work/env"
check_jumps "" POSTGRES_IMAGE=pgvector/pgvector:0.8.7-pg17 NEXTCLOUD_IMAGE=nextcloud:34.0.0-apache ODOO_IMAGE=odoo:19.0-20261203
cd "$here"

echo "== the repository's own signers file parses"
[ "$(grep -cv '^#' "$here/.github/release-signers")" -ge 1 ]
grep -v '^#' "$here/.github/release-signers" | while read -r label ns key; do
  [ "$ns" = 'namespaces="git"' ] || { echo "bad line for $label" >&2; exit 1; }
  printf '%s\n' "$key" | ssh-keygen -l -f /dev/stdin
done
echo "release path: all good"
