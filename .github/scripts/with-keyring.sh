#!/usr/bin/env bash
# Run a command the way a Linux desktop login would: inside a private D-Bus
# session with gnome-keyring's Secret Service unlocked (empty password, CI VM
# only). The session and keyring daemon end when the command does.
#
#   with-keyring.sh flutter test -d linux integration_test/secret_store_test.dart
set -euo pipefail
if [ -z "${WITH_KEYRING_SESSION:-}" ]; then
  exec env WITH_KEYRING_SESSION=1 dbus-run-session -- "$0" "$@"
fi
printf '' | gnome-keyring-daemon --unlock --daemonize --components=secrets >/dev/null
exec "$@"
