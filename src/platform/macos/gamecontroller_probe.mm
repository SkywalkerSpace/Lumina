/**
 * @file gamecontroller_probe.mm
 * @brief Command-line diagnostics for raw HID and native GameController input.
 */
#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/hid/IOHIDUsageTables.h>
#import "hid_gamepad.h"

#include <cmath>
#include <iostream>
#include <string_view>

namespace args {
  static void pumpRunLoop(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
  }

  int gamecontroller_list() {
    @autoreleasepool {
      [GCController setShouldMonitorBackgroundEvents:YES];

      // Allow GameController's asynchronous discovery to settle before taking
      // the snapshot. No virtual device is created by this command.
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.0]];

      NSArray<GCController *> *controllers = [GCController controllers];
      std::cout << "GameController controllers: " << controllers.count << std::endl;
      for (NSUInteger i = 0; i < controllers.count; ++i) {
        GCController *controller = controllers[i];
        NSString *vendor = controller.vendorName ?: @"(unknown)";
        NSString *category = controller.productCategory ?: @"(unknown)";
        NSString *profile = controller.extendedGamepad
            ? NSStringFromClass([controller.extendedGamepad class])
            : (controller.microGamepad ? NSStringFromClass([controller.microGamepad class]) : @"(none)");
        std::cout << "[" << i << "] vendor=" << vendor.UTF8String
                  << " productCategory=" << category.UTF8String
                  << " profile=" << profile.UTF8String
                  << " attached=" << (controller.isAttachedToDevice ? "yes" : "no")
                  << " playerIndex=" << controller.playerIndex << std::endl;
      }

      if (controllers.count == 0) {
        std::cout << "No controller is currently visible to GameController." << std::endl;
        return 2;
      }
      return 0;
    }
  }

  struct HIDProbeCheck {
    const char *name;
    uint32_t page, usage;
    CFIndex active, rest;
    uint32_t buttons;
    int16_t lx {}, ly {}, rx {}, ry {};
    uint8_t lt {}, rt {};
  };

  struct HIDProbeState {
    bool connected {};
    const HIDProbeCheck *check {};
    CFIndex expected {};
    bool received {};
  };

  static int probeHID() {
    @autoreleasepool {
      constexpr int index = 99;  // Outside the streaming controller slots.
      HIDProbeState state;
      IOHIDManagerRef manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
      if (!manager) return 1;
      NSDictionary *match = @{
        @kIOHIDVendorIDKey: @(NX2APPLE_HID_VID), @kIOHIDProductIDKey: @(NX2APPLE_HID_PID),
        @kIOHIDDeviceUsagePageKey: @(kHIDPage_GenericDesktop), @kIOHIDDeviceUsageKey: @(kHIDUsage_GD_GamePad),
        @kIOHIDSerialNumberKey: [NSString stringWithFormat:@"Lumina-HID-%d", index + 1],
      };
      IOHIDManagerSetDeviceMatching(manager, (__bridge CFDictionaryRef)match);
      IOHIDManagerRegisterDeviceMatchingCallback(manager, [](void *ctx, IOReturn result, void *, IOHIDDeviceRef) {
        if (result == kIOReturnSuccess) static_cast<HIDProbeState *>(ctx)->connected = true;
      }, &state);
      IOHIDManagerRegisterInputValueCallback(manager, [](void *ctx, IOReturn result, void *, IOHIDValueRef value) {
        auto &state = *static_cast<HIDProbeState *>(ctx);
        if (result != kIOReturnSuccess || !state.check) return;
        auto element = IOHIDValueGetElement(value);
        if (IOHIDElementGetUsagePage(element) == state.check->page && IOHIDElementGetUsage(element) == state.check->usage &&
            IOHIDValueGetIntegerValue(value) == state.expected) {
          state.received = true;
        }
      }, &state);
      IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
      IOReturn openResult = IOHIDManagerOpen(manager, kIOHIDOptionsTypeNone);
      HIDGamepad *device = [[HIDGamepad alloc] initWithIndex:index mode:HIDGamepadModeNX2Apple rumbleHandler:nil];
      int status = 1;
      if (openResult != kIOReturnSuccess) {
        std::cerr << "IOHIDManagerOpen failed: 0x" << std::hex << openResult << std::endl;
      } else if ([device createDevice]) {
        // Give out-of-process consumers time to attach before the first press.
        pumpRunLoop(2.0);
        std::cout << "Raw HID probe: " << NX2APPLE_HID_NAME << (state.connected ? " enumerated" : " not found") << std::endl;
        status = 2;
        if (state.connected) {
          static constexpr HIDProbeCheck checks[] = {
            {"A (bottom)", 9, 1, 1, 0, 0x1000}, {"B (right)", 9, 2, 1, 0, 0x2000},
            {"X (left)", 9, 4, 1, 0, 0x4000}, {"Y (top)", 9, 5, 1, 0, 0x8000},
            {"LB", 9, 7, 1, 0, 0x0100}, {"RB", 9, 8, 1, 0, 0x0200},
            {"Back", 9, 11, 1, 0, 0x0020}, {"Start", 9, 12, 1, 0, 0x0010},
            {"Home", 9, 13, 1, 0, 0x0400}, {"L3", 9, 14, 1, 0, 0x0040}, {"R3", 9, 15, 1, 0, 0x0080},
            {"Touchpad click", 9, 16, 1, 0, 0x100000},
            {"D-pad up", 1, 0x39, 0, 8, 0x0001}, {"D-pad right", 1, 0x39, 2, 8, 0x0008},
            {"D-pad down", 1, 0x39, 4, 8, 0x0002}, {"D-pad left", 1, 0x39, 6, 8, 0x0004},
            {"LX", 1, 0x30, 30000, 0, 0, 30000}, {"LY", 1, 0x31, -28000, 0, 0, 0, 28000},
            {"RX", 1, 0x32, -26000, 0, 0, 0, 0, -26000}, {"RY", 1, 0x35, 24000, 0, 0, 0, 0, 0, -24000},
            {"LT", 2, 0xc5, 201, 0, 0, 0, 0, 0, 0, 201}, {"RT", 2, 0xc4, 239, 0, 0, 0, 0, 0, 0, 0, 239},
          };
          status = 0;
          for (const auto &check : checks) {
            state.check = &check;
            state.expected = check.active;
            state.received = false;
            [device updateState:check.buttons leftStickX:check.lx leftStickY:check.ly
                    rightStickX:check.rx rightStickY:check.ry leftTrigger:check.lt rightTrigger:check.rt];
            pumpRunLoop(0.15);
            const bool active = state.received;
            state.expected = check.rest;
            state.received = false;
            [device updateState:0 leftStickX:0 leftStickY:0 rightStickX:0 rightStickY:0 leftTrigger:0 rightTrigger:0];
            pumpRunLoop(0.15);
            std::cout << check.name << ": active=" << (active ? "ok" : "missing")
                      << ", neutral=" << (state.received ? "ok" : "missing") << std::endl;
            if (!active || !state.received) status = 2;
          }
          state.check = nullptr;
        }
      }
      [device disconnect];
      [device release];
      IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
      if (openResult == kIOReturnSuccess) IOHIDManagerClose(manager, kIOHIDOptionsTypeNone);
      CFRelease(manager);
      return status;
    }
  }

  static int probeDualSense() {
    @autoreleasepool {
      [GCController setShouldMonitorBackgroundEvents:YES];
      __block unsigned eventCount = 0;
      GCController *target = nil;
      NSArray<GCController *> *previousControllers = [[GCController controllers] copy];
      id connectObserver = [[NSNotificationCenter defaultCenter]
          addObserverForName:GCControllerDidConnectNotification object:nil queue:nil
          usingBlock:^(NSNotification *notification) {
            GCController *controller = notification.object;
            NSLog(@"[GCProbe] connect vendor=%@ category=%@ attached=%d",
                  controller.vendorName, controller.productCategory, controller.isAttachedToDevice);
          }];
      id disconnectObserver = [[NSNotificationCenter defaultCenter]
          addObserverForName:GCControllerDidDisconnectNotification object:nil queue:nil
          usingBlock:^(NSNotification *notification) {
            GCController *controller = notification.object;
            NSLog(@"[GCProbe] disconnect vendor=%@ category=%@",
                  controller.vendorName, controller.productCategory);
          }];

      HIDGamepad *device = [[HIDGamepad alloc] initWithIndex:0 mode:HIDGamepadModeDualSense rumbleHandler:nil];
      device.diagnosticReportLogging = YES;
      if (![device createDevice]) {
        [[NSNotificationCenter defaultCenter] removeObserver:connectObserver];
        [[NSNotificationCenter defaultCenter] removeObserver:disconnectObserver];
        [previousControllers release];
        [device release];
        return 1;
      }

      // Wait for GameController discovery, then watch the matching native
      // profile while sending a changing report every 100 ms (x360w cadence).
      for (unsigned i = 0; i < 20 && !target; ++i) {
        pumpRunLoop(0.1);
        for (GCController *controller in [GCController controllers]) {
          if (![previousControllers containsObject:controller] &&
              [controller.productCategory isEqualToString:@"DualSense"] && controller.extendedGamepad) {
            target = [controller retain];
            target.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *gamepad, GCControllerElement *element) {
              (void)gamepad;
              (void)element;
              ++eventCount;
            };
            break;
          }
        }
      }

      std::cout << "Probe controller found: " << (target ? "yes" : "no")
                << ", attached=" << (target.isAttachedToDevice ? "yes" : "no") << std::endl;
      bool foundTarget = target != nil;
      for (unsigned frame = 0; frame < 100; ++frame) {
        double angle = frame * 0.21;
        static const uint32_t dpadFlags[] = {
          0x0001, 0x0009, 0x0008, 0x000a, 0x0002, 0x0006, 0x0004, 0x0005, 0x0000,
        };
        uint32_t buttons = (frame / 25 % 2 ? 0x1000 : 0) | dpadFlags[(frame / 12) % 9];
        [device updateState:buttons
                 leftStickX:(int16_t)(30000 * std::cos(angle))
                 leftStickY:(int16_t)(-30000 * std::sin(angle))
                rightStickX:0
                rightStickY:0
                leftTrigger:(uint8_t)frame
               rightTrigger:0];
        pumpRunLoop(0.1);
        if (frame % 10 == 9) {
          std::cout << "frame=" << frame + 1
                    << " attached=" << (target.isAttachedToDevice ? "yes" : "no")
                    << " GameController events=" << eventCount << std::endl;
        }
      }

      if (target) {
        target.extendedGamepad.valueChangedHandler = nil;
        [target release];
      }
      [device disconnect];
      [device release];
      [[NSNotificationCenter defaultCenter] removeObserver:connectObserver];
      [[NSNotificationCenter defaultCenter] removeObserver:disconnectObserver];
      [previousControllers release];
      return foundTarget && eventCount ? 0 : 2;
    }
  }
  int gamecontroller_probe(int argc, char **argv) {
    const std::string_view mode = argc == 1 ? argv[0] : "hid";
    if (argc <= 1 && mode == "hid") return probeHID();
    if (argc == 1 && mode == "dualsense") return probeDualSense();
    std::cerr << "Usage: --gamecontroller-probe [hid|dualsense]" << std::endl;
    return 1;
  }
}  // namespace args
