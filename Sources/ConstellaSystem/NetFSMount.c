#include "ConstellaSystem.h"

#include <NetFS/NetFS.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <sys/mount.h>

void ConstellaMountNFS(CFURLRef url, bool readOnly, bool manualRequest,
                      void (^completion)(int, CFArrayRef)) {
    CFRetain(url);
    dispatch_queue_t queue = dispatch_queue_create("Constella.NetFS", DISPATCH_QUEUE_SERIAL);
    dispatch_async(queue, ^{
        CFMutableDictionaryRef openOptions = CFDictionaryCreateMutable(
            NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFMutableDictionaryRef mountOptions = CFDictionaryCreateMutable(
            NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFDictionarySetValue(openOptions, kNAUIOptionKey, kNAUIOptionNoUI);
        CFDictionarySetValue(mountOptions, kNAUIOptionKey, kNAUIOptionNoUI);
        CFDictionarySetValue(mountOptions, kNetFSSoftMountKey, kCFBooleanFalse);
        int flags = MNT_NOSUID | MNT_NODEV | (readOnly ? MNT_RDONLY : 0);
        CFNumberRef mountFlags = CFNumberCreate(NULL, kCFNumberIntType, &flags);
        CFDictionarySetValue(mountOptions, kNetFSMountFlagsKey, mountFlags);
        CFRelease(mountFlags);

        __block bool finished = false;
        AsyncRequestID request = NULL;
        int status = NetFSMountURLAsync(url, NULL, NULL, NULL, openOptions, mountOptions,
                                       &request, queue, ^(int result, AsyncRequestID id, CFArrayRef paths) {
            if (!finished) {
                finished = true;
                completion(result, paths);
            }
        });
        CFRelease(openOptions);
        CFRelease(mountOptions);
        CFRelease(url);

        if (finished) {
            return;
        }
        if (status != 0) {
            finished = true;
            completion(status, NULL);
        } else {
            int timeout = manualRequest ? 30 : 15;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, timeout * NSEC_PER_SEC), queue, ^{
                if (!finished) {
                    finished = true;
                    int cancelled = request == NULL ? EINVAL : NetFSMountURLCancel(request);
                    // A failed cancellation may leave the OS request running.
                    completion(cancelled == 0 ? ETIMEDOUT : EINPROGRESS, NULL);
                }
            });
        }
    });
#if !OS_OBJECT_USE_OBJC
    dispatch_release(queue);
#endif
}
