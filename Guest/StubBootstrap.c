#include <dlfcn.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <string.h>
#include <unistd.h>

static const char *const kCaptureDylibFileName = "libFauxCapture.dylib";

static int faux_path_contains(const char *haystack, const char *needle) {
    return haystack != NULL && needle != NULL && strstr(haystack, needle) != NULL;
}

static int faux_path_is_networking_process(const char *executablePath) {
    if (faux_path_contains(executablePath, "WebKit.Networking")) return 1;
    if (faux_path_contains(executablePath, "NetworkingExtension")) return 1;
    if (faux_path_contains(executablePath, "SafariSafeBrowsing")) return 1;
    if (faux_path_contains(executablePath, "webprivacyd")) return 1;
    return 0;
}

// FIX: device-wide DYLD inserts the stub into every Simulator process. Heavy capture must load only
// where getUserMedia / AVFoundation clients run (apps, MobileSafari, WebContent, WebKit.GPU).
// Never load capture into Networking / Safe Browsing — that blanks Safari page loads.
static int faux_process_should_load_capture(void) {
    char executablePath[PATH_MAX];
    uint32_t executablePathSize = sizeof(executablePath);
    if (_NSGetExecutablePath(executablePath, &executablePathSize) != 0) return 0;
    if (faux_path_is_networking_process(executablePath)) return 0;

    if (faux_path_contains(executablePath, "WebKit.GPU")) return 1;
    if (faux_path_contains(executablePath, "GPUExtension")) return 1;
    if (faux_path_contains(executablePath, "WebKit.WebContent")) return 1;
    if (faux_path_contains(executablePath, "WebContentExtension")) return 1;
    if (faux_path_contains(executablePath, "MobileSafari")) return 1;
    if (faux_path_contains(executablePath, "/Containers/Bundle/Application/")) return 1;
    return 0;
}

static void faux_load_sibling_dylib(const char *fileName) {
    Dl_info stubInfo;
    if (dladdr((const void *)faux_load_sibling_dylib, &stubInfo) == 0 || stubInfo.dli_fname == NULL) {
        return;
    }

    char siblingPath[PATH_MAX];
    const char *slash = strrchr(stubInfo.dli_fname, '/');
    if (slash == NULL) return;
    size_t directoryLength = (size_t)(slash - stubInfo.dli_fname) + 1;
    if (directoryLength + strlen(fileName) >= sizeof(siblingPath)) return;
    memcpy(siblingPath, stubInfo.dli_fname, directoryLength);
    memcpy(siblingPath + directoryLength, fileName, strlen(fileName) + 1);

    void *handle = dlopen(siblingPath, RTLD_NOW | RTLD_GLOBAL);
    (void)handle;
}

__attribute__((constructor))
static void faux_stub_bootstrap(void) {
    if (!faux_process_should_load_capture()) return;
    faux_load_sibling_dylib(kCaptureDylibFileName);
}
