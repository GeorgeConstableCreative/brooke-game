#include "CMultitouch.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdatomic.h>

// MultitouchSupport is a private Apple framework. Nothing public reports raw finger positions
// to a background app. Symbols are looked up at run time, so if Apple removes them the app
// reports "no trackpad found" instead of crashing.

typedef void *MTDeviceRef;
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;
typedef struct {
    int frame;
    double timestamp;
    int identifier, state, fingerID, handID;
    MTVector normalized;
    float size;
    int reserved1;
    float angle, majorAxis, minorAxis;
    MTVector absolute;
    int reserved2[2];
    float density;
} MTTouch;
_Static_assert(sizeof(MTTouch) == 96, "MTTouch must match the framework's layout");

typedef int (*MTFrameCallback)(MTDeviceRef, MTTouch *, int, double, int);

enum { kMaxDevices = 8, kMaxTouches = 16, kMaking = 3, kTouching = 4 };

static CFArrayRef (*pCreateList)(void);
static void (*pRegister)(MTDeviceRef, MTFrameCallback);
static void (*pUnregister)(MTDeviceRef, MTFrameCallback);
static int (*pStart)(MTDeviceRef, int);
static int (*pStop)(MTDeviceRef);
static int (*pDimensions)(MTDeviceRef, int *, int *);

static MTDeviceRef devices[kMaxDevices];
static float aspects[kMaxDevices];
static atomic_int deviceCount;
static atomic_bool isActive;
static EWFrameHandler frameHandler;

static bool loadSymbols(void) {
    if (pCreateList) return true;
    void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY);
    if (!lib) return false;
    pRegister = dlsym(lib, "MTRegisterContactFrameCallback");
    pUnregister = dlsym(lib, "MTUnregisterContactFrameCallback");
    pStart = dlsym(lib, "MTDeviceStart");
    pStop = dlsym(lib, "MTDeviceStop");
    pDimensions = dlsym(lib, "MTDeviceGetSensorSurfaceDimensions");
    if (!pRegister || !pUnregister || !pStart || !pStop) return false;
    pCreateList = dlsym(lib, "MTDeviceCreateList");
    return pCreateList != NULL;
}

static int onFrame(MTDeviceRef device, MTTouch *touches, int count, double time, int frame) {
    (void)frame;
    if (!atomic_load(&isActive) || !frameHandler) return 0;
    int index = -1, total = atomic_load(&deviceCount);
    for (int i = 0; i < total; i++) if (devices[i] == device) index = i;
    if (index < 0) return 0;

    EWTouch out[kMaxTouches];
    int n = 0;
    for (int i = 0; i < count && n < kMaxTouches; i++) {
        if (touches[i].state != kMaking && touches[i].state != kTouching) continue;
        out[n++] = (EWTouch){ touches[i].identifier, touches[i].normalized.position.x, touches[i].normalized.position.y };
    }
    frameHandler(index, aspects[index], out, n, time);
    return 0;
}

void EWSetActive(bool active) { atomic_store(&isActive, active); }

void EWStop(void) {
    int total = atomic_exchange(&deviceCount, 0);
    for (int i = 0; i < total; i++) {
        pUnregister(devices[i], onFrame);
        pStop(devices[i]);
        // Deliberately not released: the framework may still be finishing a callback.
    }
}

int EWStart(EWFrameHandler handler) {
    EWStop();
    if (!loadSymbols()) return 0;
    CFArrayRef list = pCreateList();
    if (!list) return 0;
    frameHandler = handler;

    int n = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(list) && n < kMaxDevices; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        int w = 0, h = 0;
        float aspect = 1.6f;
        if (pDimensions && pDimensions(device, &w, &h) == 0 && w > 0 && h > 0) {
            aspect = (float)w / (float)h;
            // Skip a Magic Mouse (taller than wide) and a Touch Bar (a thin strip).
            if (aspect < 1.0f || aspect > 3.0f) continue;
        }
        CFRetain(device);
        devices[n] = device;
        aspects[n] = aspect;
        n++;
    }
    CFRelease(list);
    atomic_store(&deviceCount, n);
    for (int i = 0; i < n; i++) {
        pRegister(devices[i], onFrame);
        pStart(devices[i], 0);
    }
    return n;
}
