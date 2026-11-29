#pragma once

#include <stdint.h>

// Local virtual-only identity; 0xffff is reserved, not an assigned USB vendor ID.
#define NX2APPLE_HID_VID 0xffff
#define NX2APPLE_HID_PID 0x4c55
#define NX2APPLE_HID_NAME "Lumina HID Gamepad"

static const uint8_t kNX2AppleReportDescriptor[] = {
    0x05, 0x01, 0x09, 0x05, 0xa1, 0x01, // Generic Desktop / Game Pad application
    0x85, 0x01,                         // Report ID 1
    0x05, 0x09, 0x19, 0x01, 0x29, 0x10, // Button usages 1..16
    0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x10, 0x81, 0x02,
    0x05, 0x01, 0x09, 0x39,             // Hat switch (8 = null)
    0x15, 0x00, 0x25, 0x07, 0x35, 0x00, 0x46, 0x3b, 0x01, 0x65, 0x14,
    0x75, 0x04, 0x95, 0x01, 0x81, 0x42, 0x81, 0x03, // Hat + four padding bits
    0x45, 0x00, 0x65, 0x00,             // Reset physical max and unit
    0x09, 0x30, 0x09, 0x31, 0x09, 0x32, 0x09, 0x35, // X, Y, Z, Rz
    0x16, 0x00, 0x80, 0x26, 0xff, 0x7f, // Signed 16-bit sticks
    0x75, 0x10, 0x95, 0x04, 0x81, 0x02,
    0x05, 0x02, 0x09, 0xc5, 0x09, 0xc4, // Simulation / Brake (LT), Accelerator (RT)
    0x15, 0x00, 0x26, 0xff, 0x00, 0x75, 0x08, 0x95, 0x02, 0x81, 0x02,
    0xc0,
};

typedef struct {
    uint8_t id;
    uint8_t buttons[2];
    uint8_t hat;
    uint8_t sticks[8]; // Four little-endian int16 values
    uint8_t triggers[2];
} NX2AppleHIDReport;

static inline NX2AppleHIDReport nx2AppleReport(uint32_t flags,
        int16_t lx, int16_t ly, int16_t rx, int16_t ry, uint8_t lt, uint8_t rt) {
    // Face buttons are mapped by physical position. nxnative's generic raw HID
    // layout uses 8BitDo D-input usage numbers, not Xbox or Nintendo labels.
    const uint32_t flagByUsage[] = {
        0x1000, 0x2000, 0, 0x4000, 0x8000, 0, 0x0100, 0x0200,
        0, 0, 0x0020, 0x0010, 0x0400, 0x0040, 0x0080, 0x100000,
    };
    uint16_t buttons = 0;
    for (unsigned i = 0; i < 16; ++i) {
        if (flags & flagByUsage[i]) buttons |= (uint16_t)(1u << i);
    }
    const int x = !!(flags & 0x0008) - !!(flags & 0x0004);
    const int y = !!(flags & 0x0002) - !!(flags & 0x0001);
    const uint8_t hats[] = {7, 0, 1, 6, 8, 2, 5, 4, 3};
    NX2AppleHIDReport report = {1, {(uint8_t)buttons, (uint8_t)(buttons >> 8)},
                              hats[(y + 1) * 3 + x + 1], {0}, {lt, rt}};
    // Sunshine's positive Y points up; HID's positive Y points down.
    const int32_t axes[] = {lx, -(int32_t)ly, rx, -(int32_t)ry};
    for (unsigned i = 0; i < 4; ++i) {
        const uint16_t axis = (uint16_t)(axes[i] > INT16_MAX ? INT16_MAX : axes[i]);
        report.sticks[2 * i] = (uint8_t)axis;
        report.sticks[2 * i + 1] = (uint8_t)(axis >> 8);
    }
    return report;
}
