#ifndef CONSTELLA_SYSTEM_H
#define CONSTELLA_SYSTEM_H

#include <CoreFoundation/CoreFoundation.h>

void ConstellaMountNFS(CFURLRef _Nonnull url, bool readOnly, bool manualRequest,
                      void (^ _Nonnull completion)(int status, CFArrayRef _Nullable paths));

#endif
