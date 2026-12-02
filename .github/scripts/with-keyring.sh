#!/usr/bin/env bash
# Run a command the way a Linux desktop login would: inside a private D-Bus
# session with gnome-keyring's Secret Service unlocked. The session and
# keyring daemon end when the command does.
#
#   with-keyring.sh flutter test -d linux integration_test/secret_store_test.dart
#
# Unlocking with a password creates the "login" keyring, which is the default
# collection, so nothing asks to create one (an empty password does not
# create it, and the resulting prompt hangs with no one to answer it). The
# password is a fixed throwaway for disposable CI VMs and containers only.
set -euo pipefail
if [ -z "${WITH_KEYRING_SESSION:-}" ]; then
  exec env WITH_KEYRING_SESSION=1 dbus-run-session -- "$0" "$@"
fi
printf 'ci-throwaway' | gnome-keyring-daemon --unlock --daemonize --components=secrets >/dev/null
exec "$@"
