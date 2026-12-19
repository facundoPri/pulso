// Control de respuesta por HID FF00. Solo se admite el ajuste VCP 0xF7.
#include "Panel.h"
#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/hid/IOHIDManager.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef uint8_t ByteVal;
typedef struct {
    IOHIDDeviceRef device;
    CGDirectDisplayID display;
    ByteVal buf[64], answer[64], key, session;
    bool received;
} Channel;

int PanelPower(void) {
    CFTypeRef snapshot = IOPSCopyPowerSourcesInfo();
    if (!snapshot) return -1;
    CFStringRef source = IOPSGetProvidingPowerSourceType(snapshot);
    int result = -1;
    if (source && CFEqual(source, CFSTR(kIOPSACPowerValue))) result = 1;
    if (source && CFEqual(source, CFSTR(kIOPSBatteryPowerValue))) result = 0;
    CFRelease(snapshot);
    return result;
}

// La selección de modos de video es genérica. El protocolo USB es específico.
static CGDirectDisplayID supportedDisplay(void) {
    CGDirectDisplayID ids[32], external = kCGNullDirectDisplay;
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(32, ids, &count) != kCGErrorSuccess || count >= 32)
        return kCGNullDirectDisplay;
    for (uint32_t i = 0; i < count; i++) {
        if (CGDisplayIsBuiltin(ids[i])) continue;
        // No hay forma segura de asociar un cable USB a una salida entre varias.
        if (external != kCGNullDirectDisplay || !CGDisplayIsActive(ids[i]) || CGDisplayIsInMirrorSet(ids[i]))
            return kCGNullDirectDisplay;
        external = ids[i];
    }
    if (external == kCGNullDirectDisplay || CGDisplayVendorNumber(external) != 0x1e6d)
        return kCGNullDirectDisplay;
    uint32_t model = CGDisplayModelNumber(external);
    return (model == 0x5bee || model == 0x5bbf || model == 0x5bc0) ? external : kCGNullDirectDisplay;
}

static int prop(IOHIDDeviceRef device, CFStringRef key) {
    int val = -1;
    CFTypeRef v = IOHIDDeviceGetProperty(device, key);
    if (v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberIntType, &val);
    return val;
}

static bool supportedInterface(IOHIDDeviceRef device) {
    CFTypeRef transport = IOHIDDeviceGetProperty(device, CFSTR(kIOHIDTransportKey));
    return transport && CFEqual(transport, CFSTR(kIOHIDTransportUSBValue)) &&
           prop(device, CFSTR(kIOHIDVendorIDKey)) == 0x043e &&
           prop(device, CFSTR(kIOHIDProductIDKey)) == 0x9a8a &&
           prop(device, CFSTR(kIOHIDPrimaryUsagePageKey)) == 0xff00 &&
           prop(device, CFSTR(kIOHIDPrimaryUsageKey)) == 1 &&
           prop(device, CFSTR(kIOHIDMaxInputReportSizeKey)) == 64 &&
           prop(device, CFSTR(kIOHIDMaxOutputReportSizeKey)) == 64;
}

static ByteVal parity(const ByteVal *p, int length) {
    ByteVal out = 0;
    for (int i = 0; i < length; i++) out ^= p[i];
    return out;
}

static void reply(void *ctx, IOReturn result, void *sender, IOHIDReportType type,
                  uint32_t id, uint8_t *b, CFIndex n) {
    (void)sender;
    Channel *c = ctx;
    if (result || type != kIOHIDReportTypeInput || id || n > 64 || n < 4 || c->received) return;
    if (b[1] != c->key || b[2] != c->session || b[3] != 0 || b[0] > n || b[0] < 4) return;
    memcpy(c->answer, b, n);
    c->received = true;
}

static bool ask(Channel *c, ByteVal msg[64], bool wait) {
    c->key = msg[1];
    c->received = false;
    memset(c->answer, 0, sizeof c->answer);
    IOReturn rc = IOHIDDeviceSetReport(c->device, kIOHIDReportTypeOutput, 0, msg, 64);
    if (rc != kIOReturnSuccess) return false;
    if (!wait) return true;
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + 0.65;
    while (!c->received && CFAbsoluteTimeGetCurrent() < end)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.025, true);
    return c->received;
}

static int getResponse(Channel *c, ByteVal seq) {
    ByteVal get[64] = {8, seq, c->session, 3, 5, 0, 3, 0x37, 0x51, 0x82, 1, 0xf7, 0};
    get[12] = 0x6e ^ parity(get + 8, 4);
    ByteVal read[64] = {8, seq + 1, c->session, 4, 11, 0, 11, 0x37};
    if (!ask(c, get, false)) return -1;
    usleep(80000);
    if (!ask(c, read, true) || c->answer[0] != 15) return -1;
    const ByteVal *d = c->answer + 4;
    if (d[0] != 0x6e || d[1] != 0x88 || d[2] != 2 || d[3] || d[4] != 0xf7 ||
        parity(d, 11) != 0x50 || d[8] || d[9] > 3) return -1;
    return d[9];
}

static int transaction(Channel *c, int target, int expected, int *before) {
    ByteVal hello[64] = {7, 0, c->session, 1, 0x80, 0x1a, 6};
    if (!ask(c, hello, true) || c->answer[0] < 12 || memcmp(c->answer + 9, "HID", 3)) return -1;
    usleep(150000);
    *before = getResponse(c, 1);
    if (*before < 0) {
        usleep(200000);
        *before = getResponse(c, 3);
    }
    if (*before < 0 || target == -1 || target == *before) return *before;
    if (*before != expected || target < 1 || target > 3) return -2;

    // Set VCP F7, sin guardar ajustes globales ni acceder al canal de servicio.
    ByteVal set[64] = {8, 5, c->session, 3, 7, 0, 3, 0x37, 0x51, 0x84, 3, 0xf7, 0, (ByteVal)target, 0};
    set[14] = 0x6e ^ parity(set + 8, 6);
    usleep(110000);
    if (supportedDisplay() != c->display || !supportedInterface(c->device)) return -4;
    if (!ask(c, set, false)) return -3;
    usleep(300000);
    int now = getResponse(c, 6);
    if (now != target) {
        usleep(320000);
        now = getResponse(c, 8);
    }
    return now;
}

int PanelResponse(int requested, int expected, int *before) {
    if (!before) return -1;
    *before = -1;
    if (requested != -1 && (requested < 1 || requested > 3 || expected < 0 || expected > 3)) return -2;
    CGDirectDisplayID display = supportedDisplay();
    if (display == kCGNullDirectDisplay) return -4;

    IOHIDManagerRef manager = IOHIDManagerCreate(NULL, 0);
    if (!manager) return -1;
    int vendor = 0x043e, product = 0x9a8a, page = 0xff00;
    const void *keys[] = {
        CFSTR(kIOHIDVendorIDKey), CFSTR(kIOHIDProductIDKey), CFSTR(kIOHIDPrimaryUsagePageKey)
    };
    const void *values[] = {
        CFNumberCreate(NULL, kCFNumberIntType, &vendor),
        CFNumberCreate(NULL, kCFNumberIntType, &product),
        CFNumberCreate(NULL, kCFNumberIntType, &page)
    };
    CFDictionaryRef match = CFDictionaryCreate(NULL, keys, values, 3,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    for (int i = 0; i < 3; i++) CFRelease(values[i]);
    if (!match) {
        CFRelease(manager);
        return -1;
    }
    IOHIDManagerSetDeviceMatching(manager, match);
    CFRelease(match);
    CFSetRef devices = IOHIDManagerCopyDevices(manager);
    int result = -1;
    if (devices && CFSetGetCount(devices) == 1) {
        IOHIDDeviceRef device = NULL;
        CFSetGetValues(devices, (const void **)&device);
        if (device && supportedInterface(device) &&
            IOHIDDeviceOpen(device, kIOHIDOptionsTypeNone) == kIOReturnSuccess) {
            Channel c = {.device = device, .display = display, .session = (ByteVal)(1 + arc4random_uniform(254))};
            IOHIDDeviceRegisterInputReportCallback(device, c.buf, 64, reply, &c);
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
            result = transaction(&c, requested, expected, before);
            IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
            IOHIDDeviceClose(device, 0);
        }
    }
    if (devices) CFRelease(devices);
    CFRelease(manager);
    return result;
}
