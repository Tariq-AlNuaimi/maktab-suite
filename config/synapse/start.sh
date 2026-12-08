#!/bin/sh
# Renders homeserver.yaml from the template (values from the environment),
# creates the signing key on first start, then hands over to the image's
# own start script (which drops to the synapse user).
set -eu
CONF=/data/homeserver.yaml
python3 - <<'PY'
import os, string
src = open("/config/homeserver.yaml.template").read()
open("/data/homeserver.yaml", "w").write(string.Template(src).substitute(os.environ))
PY
chmod 600 "$CONF"
[ -f /data/signing.key ] || python3 -m synapse.app.homeserver -c "$CONF" --generate-keys
mkdir -p /data/media_store
chown -R 991:991 /data   # the image runs Synapse as uid/gid 991
export SYNAPSE_CONFIG_PATH="$CONF"
exec /start.py run
