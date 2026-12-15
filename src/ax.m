#import <AppKit/AppKit.h>
#include "misc/ax.h"
#include "misc/extern.h"
#include <dlfcn.h>

extern void _AXUIElementGetWindow(CFTypeRef window, uint32_t* wid);

static bool ax_can_read_focus(pid_t pid) {
  if (@available(macOS 27.3, *)) {
    const CFStringRef* target_option = dlsym(RTLD_DEFAULT, "kAXTrustedCheckOptionTargetBundleIdentifier");
    if (!target_option || !*target_option) return false;
    @autoreleasepool {
      NSString* bundle_id = [NSRunningApplication runningApplicationWithProcessIdentifier:pid].bundleIdentifier;
      if (!bundle_id.length) return false;
      NSDictionary* options = @{(__bridge NSString*)*target_option: bundle_id};
      return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    }
  }
  return AXIsProcessTrusted();
}

uint32_t ax_get_front_window(int cid) {
  ProcessSerialNumber psn = {0};
  if (_SLPSGetFrontProcess(&psn) != noErr) return 0;
  int target_cid = 0;
  if (SLSGetConnectionIDForPSN(cid, &psn, &target_cid) != kCGErrorSuccess) return 0;

  pid_t pid = 0;
  if (SLSConnectionGetPID(target_cid, &pid) != kCGErrorSuccess || pid <= 0) return 0;
  if (!ax_can_read_focus(pid)) return 0;

  AXUIElementRef app = AXUIElementCreateApplication(pid);
  if (!app) return 0;
  // Focus is advisory: a busy foreign app must not hold our drawing thread
  // for the accessibility API's default timeout. The caller has a server fallback.
  if (AXUIElementSetMessagingTimeout(app, 0.008f) != kAXErrorSuccess) {
    CFRelease(app);
    return 0;
  }
  CFTypeRef window = NULL;
  AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute, &window);
  CFRelease(app);
  if (!window) return 0;
  uint32_t wid = 0;
  if (error == kAXErrorSuccess && CFGetTypeID(window) == AXUIElementGetTypeID()
      && AXUIElementSetMessagingTimeout((AXUIElementRef)window, 0.008f) == kAXErrorSuccess) {
    _AXUIElementGetWindow(window, &wid);
  }
  CFRelease(window);
  return wid;
}
