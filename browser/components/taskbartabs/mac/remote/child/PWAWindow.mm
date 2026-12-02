/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "PWAWindow.h"

#import <QuartzCore/QuartzCore.h>

#include "CocoaPrivate.h"
#include "PWAWindowChild.h"
#include "nsCocoaUtils.h"

using mozilla::LayoutDeviceIntRect;
using mozilla::pwa::PWAWindowChild;

@implementation PWAWindow

- (BOOL)canBecomeKeyWindow {
  return YES;
}

- (BOOL)canBecomeMainWindow {
  return YES;
}

@end

@implementation PWAWindowDelegate

- (instancetype)initWithOwner:(PWAWindowChild*)aOwner {
  if ((self = [super init])) {
    mOwner = aOwner;
  }
  return self;
}

- (void)clearOwner {
  mOwner = nullptr;
}

- (void)windowDidResize:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->FrameChanged();
  }
}

- (void)windowDidMove:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->FrameChanged();
  }
}

- (void)windowDidBecomeKey:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->KeyStateChanged(true);
  }
}

- (void)windowDidResignKey:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->KeyStateChanged(false);
  }
}

- (void)windowDidChangeOcclusionState:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->OcclusionChanged();
  }
}

- (void)windowWillStartLiveResize:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->LiveResizeChanged(true);
  }
}

- (void)windowDidEndLiveResize:(NSNotification*)aNotification {
  if (mOwner) {
    mOwner->LiveResizeChanged(false);
  }
}

- (BOOL)windowShouldClose:(NSWindow*)aSender {
  if (mOwner) {
    mOwner->CloseRequested();
  }
  // The main process closes the window.
  return NO;
}

@end

@implementation PWAHostView

- (instancetype)initWithFrame:(NSRect)aFrame
                        owner:(PWAWindowChild*)aOwner
               layerContextId:(uint32_t)aContextId {
  if (!(self = [super initWithFrame:aFrame])) {
    return nil;
  }
  mOwner = aOwner;
  self.wantsLayer = YES;
  self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;

  CALayerHost* layerHost = [[CALayerHost alloc] init];
  layerHost.contextId = aContextId;
  layerHost.anchorPoint = CGPointZero;
  layerHost.position = CGPointZero;
  mLayerHost = layerHost;
  [self.layer addSublayer:mLayerHost];
  [self layoutLayerHost];
  return self;
}

- (void)dealloc {
  [mLayerHost release];
  [mTrackingArea release];
  [super dealloc];
}

- (void)clearOwner {
  mOwner = nullptr;
}

- (void)setDraggableRects:(nsTArray<LayoutDeviceIntRect>&&)aRects {
  mDraggableRects = std::move(aRects);
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)wantsUpdateLayer {
  return YES;
}

- (void)updateLayer {
}

- (void)layoutLayerHost {
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  mLayerHost.bounds = self.bounds;
  [CATransaction commit];
}

- (void)setFrameSize:(NSSize)aSize {
  [super setFrameSize:aSize];
  [self layoutLayerHost];
}

- (void)updateTrackingAreas {
  if (mTrackingArea) {
    [self removeTrackingArea:mTrackingArea];
    [mTrackingArea release];
  }
  mTrackingArea = [[NSTrackingArea alloc]
      initWithRect:NSZeroRect
           options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved |
                   NSTrackingActiveAlways | NSTrackingInVisibleRect
             owner:self
          userInfo:nil];
  [self addTrackingArea:mTrackingArea];
  [super updateTrackingAreas];
}

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent*)aEvent {
  return YES;
}

- (BOOL)mouseDownCanMoveWindow {
  return NO;
}

- (BOOL)isInDraggableRegion:(NSEvent*)aEvent {
  NSPoint point = [self convertPoint:aEvent.locationInWindow fromView:nil];
  CGFloat scale = self.window.backingScaleFactor;
  for (const LayoutDeviceIntRect& rect : mDraggableRects) {
    if (NSPointInRect(point,
                      nsCocoaUtils::DevPixelsToCocoaPoints(rect, scale))) {
      return YES;
    }
  }
  return NO;
}

- (void)forward:(NSEvent*)aEvent {
  if (mOwner) {
    mOwner->ForwardEvent(aEvent);
  }
}

- (void)mouseDown:(NSEvent*)aEvent {
  // A drag tracks the mouse until it's released, so the main process only sees
  // the clicks it needs for the titlebar double-click action.
  if (aEvent.clickCount < 2 && [self isInDraggableRegion:aEvent]) {
    [self.window performWindowDragWithEvent:aEvent];
    return;
  }
  [self forward:aEvent];
}

- (void)mouseUp:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)mouseDragged:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)mouseMoved:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)mouseEntered:(NSEvent*)aEvent {
}
- (void)mouseExited:(NSEvent*)aEvent {
  if (mOwner) {
    mOwner->ForwardMouseExited();
  }
}
- (void)rightMouseDown:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)rightMouseUp:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)rightMouseDragged:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)otherMouseDown:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)otherMouseUp:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)otherMouseDragged:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)scrollWheel:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)magnifyWithEvent:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)smartMagnifyWithEvent:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)rotateWithEvent:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)swipeWithEvent:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)keyDown:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)keyUp:(NSEvent*)aEvent {
  [self forward:aEvent];
}
- (void)flagsChanged:(NSEvent*)aEvent {
  [self forward:aEvent];
}

// Gecko handles its own shortcuts, so key equivalents go to the main process
// rather than to this process's menus.
- (BOOL)performKeyEquivalent:(NSEvent*)aEvent {
  if (aEvent.type != NSEventTypeKeyDown || self.window.firstResponder != self) {
    return NO;
  }
  // Cmd+Q quits the app, which for a PWA means closing its window rather than
  // quitting Firefox.
  if ((aEvent.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask) ==
          NSEventModifierFlagCommand &&
      [aEvent.charactersIgnoringModifiers isEqualToString:@"q"]) {
    if (mOwner) {
      mOwner->CloseRequested();
    }
    return YES;
  }
  [self forward:aEvent];
  return YES;
}

@end
