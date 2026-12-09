#ifndef CONSTELLA_SYSTEM_H
#define CONSTELLA_SYSTEM_H

#include <CoreFoundation/CoreFoundation.h>

void ConstellaMountNFS(CFURLRef _Nonnull url, CFURLRef _Nullable mountPoint,
                      bool readOnly, bool manualRequest,
                      void (^ _Nullable lateCompletion)(void),
                      void (^ _Nonnull completion)(int status, CFArrayRef _Nullable paths));

#endif
