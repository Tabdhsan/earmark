// Temporary: folds or turns the iPhone Duo simulator by posting the event Device Hub's slider posts.
// Trimmed from github.com/WhitenWhiten/iphone-duo-simulator-skill (MIT).
//   duo_fold set <0 shut..180 flat>  |  duo_fold orient <portrait|landscape-left>
#include <CoreFoundation/CoreFoundation.h>
#include <mach/mach_time.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
typedef struct __IOHIDEvent *EventRef;
typedef struct __IOHIDEventSystemClient *ClientRef;
extern EventRef IOHIDEventCreateVendorDefinedEvent(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, const uint8_t *, CFIndex, uint32_t);
extern ClientRef IOHIDEventSystemClientCreateWithType(CFAllocatorRef, int, CFDictionaryRef);
extern void IOHIDEventSystemClientDispatchEvent(ClientRef, EventRef);
extern CFDataRef IOCFSerialize(CFTypeRef, CFOptionFlags);
int main(int argc, char **argv) {
    if (argc != 3) return 64;
    ClientRef client = IOHIDEventSystemClientCreateWithType(NULL, 4, NULL);
    if (!client) return 1;
    int hinge = strcmp(argv[1], "set") == 0;
    double deg = atof(argv[2]);
    CFTypeRef value = hinge ? (CFTypeRef)CFNumberCreate(NULL, kCFNumberDoubleType, &deg)
                            : (CFTypeRef)CFStringCreateWithCString(NULL, argv[2], kCFStringEncodingUTF8);
    const void *k[] = {CFSTR("provider"), CFSTR("source"), CFSTR("type"), CFSTR("value")};
    const void *v[] = {CFSTR("com.apple.Virtualization"), hinge ? CFSTR("hinge-slider-control") : CFSTR("orientation-picker-control"),
                       hinge ? CFSTR("range") : CFSTR("enum"), value};
    CFDictionaryRef d = CFDictionaryCreate(NULL, k, v, 4, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDataRef data = IOCFSerialize(d, 1);
    EventRef e = IOHIDEventCreateVendorDefinedEvent(NULL, mach_absolute_time(), 0xFF61, 0x5B, 0, CFDataGetBytePtr(data), CFDataGetLength(data), 0);
    IOHIDEventSystemClientDispatchEvent(client, e);
    usleep(200000);
    return 0;
}
