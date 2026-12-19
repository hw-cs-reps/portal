#include <dirent.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <string>
#include <vector>

#include "my_application.h"

namespace {

// The kernel driver behind /dev/dri/<node>, e.g. "i915", "amdgpu", "nvidia".
std::string DriverOf(const std::string& node) {
  char buf[PATH_MAX];
  std::string link = "/sys/class/drm/" + node + "/device/driver";
  ssize_t n = readlink(link.c_str(), buf, sizeof(buf) - 1);
  if (n <= 0) return "";
  buf[n] = '\0';
  const char* slash = strrchr(buf, '/');
  return slash ? slash + 1 : buf;
}

// The sign-in browser (WPE WebKit) draws pages on a graphics card it picks
// itself. On laptops with two (Intel or AMD plus Nvidia) it can pick the
// Nvidia card, where its renderer can't start on Nvidia's own driver: the
// page process crashes and every sign-in page stays blank. Point it at the
// other card instead. Does nothing if the student set WPE_DRM_DEVICE, or if
// there's only one card.
void PreferNonNvidiaCardForWebKit() {
  if (getenv("WPE_DRM_DEVICE") != nullptr) return;
  DIR* dir = opendir("/dev/dri");
  if (dir == nullptr) return;
  std::vector<std::string> other;
  bool has_nvidia = false;
  while (dirent* e = readdir(dir)) {
    if (strncmp(e->d_name, "card", 4) != 0) continue;
    std::string driver = DriverOf(e->d_name);
    if (driver == "nvidia") {
      has_nvidia = true;
    } else if (!driver.empty()) {
      other.push_back(std::string("/dev/dri/") + e->d_name);
    }
  }
  closedir(dir);
  if (has_nvidia && !other.empty()) {
    setenv("WPE_DRM_DEVICE", other.front().c_str(), 0);
  }
}

}  // namespace

int main(int argc, char** argv) {
  PreferNonNvidiaCardForWebKit();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
