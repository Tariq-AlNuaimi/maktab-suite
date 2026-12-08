#!/bin/sh
# Runs inside the Element container at start-up (nginx entrypoint hook, after the
# image copies its default config): writes config.json for this suite's domain.
set -eu
mkdir -p /tmp/element-web-config
# shellcheck disable=SC2016  # the variable list is for envsubst, not the shell
envsubst '${DOMAIN} ${SUITE_NAME}' < /config/config.json.template > /tmp/element-web-config/config.json
echo "maktab: Element config written for ${DOMAIN}"
