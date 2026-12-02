#include <stdlib.h>
#include <unistd.h>

#include <string>

#include "my_application.h"

// Whether a PipeWire server socket exists where libpipewire looks for one
// (pipewire 1.6, module-protocol-native/local-socket.c): PIPEWIRE_REMOTE
// names the socket, else "pipewire-0" in PIPEWIRE_RUNTIME_DIR, else
// XDG_RUNTIME_DIR, else USERPROFILE, and then in /run/pipewire.
static bool pipewire_server_present() {
  const char* remote = getenv("PIPEWIRE_REMOTE");
  if (remote != nullptr && remote[0] != '\0') return true;  // leave it to mpv
  const char* dir = getenv("PIPEWIRE_RUNTIME_DIR");
  if (dir == nullptr) dir = getenv("XDG_RUNTIME_DIR");
  if (dir == nullptr) dir = getenv("USERPROFILE");
  if (dir != nullptr && access((std::string(dir) + "/pipewire-0").c_str(),
                               F_OK) == 0) {
    return true;
  }
  return access("/run/pipewire/pipewire-0", F_OK) == 0;
}

int main(int argc, char** argv) {
  // Every player asks mpv for its audio device list, and mpv builds that list
  // by trying each audio output, PipeWire first. With no PipeWire server
  // running, libpipewire 1.6 sometimes never stops the thread it started for
  // that try (pw_thread_loop_stop waits forever once several players exist),
  // and the whole app freezes. Without a server PipeWire cannot work anyway,
  // so point it at a plugin folder that cannot exist: libpipewire then fails
  // before starting that thread, and mpv moves on to PulseAudio and ALSA.
  // This must happen before any thread starts, as setenv is not thread-safe.
  if (!pipewire_server_present()) setenv("SPA_PLUGIN_DIR", "/dev/null", 0);

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
