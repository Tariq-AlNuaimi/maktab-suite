#!/bin/sh
# Renders homeserver.yaml from the template (values from the environment),
# creates the signing key on first start, then hands over to the image's
# own start script (which drops to the synapse user).
set -eu
CONF=/data/homeserver.yaml
python3 - <<'PY'
import os, string
src = open("/config/homeserver.yaml.template").read()
# MATRIX_FEDERATION: empty = no other Matrix servers, "*" = all, else a list
fed = os.environ.get("MATRIX_FEDERATION", "").strip()
if fed == "*":
    block = "# federation open to every Matrix server (MATRIX_FEDERATION=*)"
else:
    servers = [s.strip() for s in fed.split(",") if s.strip()]
    block = "federation_domain_whitelist: [%s]" % ", ".join('"%s"' % s for s in servers)
env = dict(os.environ, MATRIX_FEDERATION_CONFIG=block)
open("/data/homeserver.yaml", "w").write(string.Template(src).substitute(env))
PY
chmod 600 "$CONF"
[ -f /data/signing.key ] || python3 -m synapse.app.homeserver -c "$CONF" --generate-keys
mkdir -p /data/media_store
chown -R 991:991 /data   # the image runs Synapse as uid/gid 991
export SYNAPSE_CONFIG_PATH="$CONF"
exec /start.py run
