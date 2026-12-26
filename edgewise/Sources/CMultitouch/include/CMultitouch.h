#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H
#include <stdbool.h>

typedef struct {
    int id;
    float x, y; // 0...1 from the bottom left
} EWTouch;

/// Called on a background thread. `aspect` is trackpad width divided by height.
typedef void (*EWFrameHandler)(int device, float aspect, const EWTouch *touches, int count, double time);

/// Finds every trackpad and starts listening. Returns how many were found. Safe to call again after sleep.
int EWStart(EWFrameHandler handler);
void EWStop(void);

/// While false, frames are dropped before they are read.
void EWSetActive(bool active);
#endif
