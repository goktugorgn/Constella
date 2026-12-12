#ifndef CONSTELLA_SYSTEM_H
#define CONSTELLA_SYSTEM_H

#include <CoreFoundation/CoreFoundation.h>

void ConstellaMountShare(CFURLRef _Nonnull url, CFURLRef _Nullable mountPoint,
                      bool readOnly, bool manualRequest, bool allowAuthenticationUI, bool forceAuthenticationUI,
                      void (^ _Nullable lateCompletion)(void),
                      void (^ _Nonnull completion)(int status, CFArrayRef _Nullable paths));

#endif
