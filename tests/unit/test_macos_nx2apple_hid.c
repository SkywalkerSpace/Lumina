#include "nx2apple_gamepad.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    const uint8_t neutral[] = {1, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
    _Static_assert(sizeof(NX2AppleHIDReport) == sizeof(neutral), "generic HID input report size");
    NX2AppleHIDReport report = nx2AppleReport(0, 0, 0, 0, 0, 0, 0);
    assert(memcmp(&report, neutral, sizeof(neutral)) == 0);

    const struct { uint32_t flag; unsigned usage; } buttons[] = {
        {0x1000, 1}, {0x2000, 2}, {0x4000, 4}, {0x8000, 5}, {0x0100, 7}, {0x0200, 8},
        {0x0020, 11}, {0x0010, 12}, {0x0400, 13}, {0x0040, 14}, {0x0080, 15}, {0x100000, 16},
    };
    for (unsigned i = 0; i < sizeof(buttons) / sizeof(buttons[0]); ++i) {
        report = nx2AppleReport(buttons[i].flag, 0, 0, 0, 0, 0, 0);
        assert((report.buttons[0] | (unsigned)report.buttons[1] << 8) == 1u << (buttons[i].usage - 1));
    }
    const uint32_t directions[] = {1, 9, 8, 10, 2, 6, 4, 5, 0};
    for (unsigned i = 0; i < sizeof(directions) / sizeof(directions[0]); ++i) {
        assert(nx2AppleReport(directions[i], 0, 0, 0, 0, 0, 0).hat == i);
    }

    const uint8_t extremes[] = {0x00, 0x80, 0xff, 0x7f, 0xff, 0x7f, 0x01, 0x80};
    report = nx2AppleReport(0, INT16_MIN, INT16_MIN, INT16_MAX, INT16_MAX, 137, 255);
    assert(memcmp(report.sticks, extremes, sizeof(extremes)) == 0);
    assert(report.triggers[0] == 137 && report.triggers[1] == 255);
    assert(report.buttons[0] == 0 && report.buttons[1] == 0);
    puts("NX2Apple HID report tests passed");
}
