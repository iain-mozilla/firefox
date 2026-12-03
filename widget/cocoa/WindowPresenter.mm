/* -*- Mode: C++; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "WindowPresenter.h"

#include "MOZDynamicCursor.h"
#include "mozilla/StaticPrefs_mozilla.h"
#include "nsChildView.h"
#include "nsCocoaWindow.h"
#include "nsObjCExceptions.h"
#include "prenv.h"

using namespace mozilla;
using namespace mozilla::widget;

@interface NonDraggableView : NSView
@end

@implementation NonDraggableView
- (BOOL)mouseDownCanMoveWindow {
  return NO;
}
- (NSView*)hitTest:(NSPoint)aPoint {
  return nil;
}
- (NSRect)_opaqueRectForWindowMoveWhenInTitlebar {
  // In NSWindows that use NSWindowStyleMaskFullSizeContentView, NSViews which
  // overlap the titlebar do not disable window dragging in the overlapping
  // areas even if they return NO from mouseDownCanMoveWindow. This can have
  // unfortunate effects: For example, dragging tabs in a browser window would
  // move the window if those tabs are in the titlebar.
  // macOS does not seem to offer a documented way to opt-out of the forced
  // window dragging in the titlebar.
  // Overriding _opaqueRectForWindowMoveWhenInTitlebar is an undocumented way
  // of opting out of this behavior. This method was added in 10.11 and is used
  // by some NSControl subclasses to prevent window dragging in the titlebar.
  // The function which assembles the draggable area of the window calls
  // _opaqueRect for the content area and _opaqueRectForWindowMoveWhenInTitlebar
  // for the titlebar area, on all visible NSViews. The default implementation
  // of _opaqueRect returns [self visibleRect], and the default implementation
  // of _opaqueRectForWindowMoveWhenInTitlebar returns NSZeroRect unless it's
  // overridden.
  //
  // Since this view is constructed and used such that its entire bounds is the
  // relevant region, we just return our bounds.
  return self.bounds;
}
@end

// Some NSView methods (e.g. setFrame and setHidden) invalidate the view's
// bounds in our window. However, we don't want these invalidations because
// they are unnecessary and because they actually slow us down since we
// block on the compositor inside drawRect.
// When we actually need something invalidated, there will be an explicit call
// to Invalidate from Gecko, so turning these automatic invalidations off
// won't hurt us in the non-OMTC case.
// The invalidations inside these NSView methods happen via a call to the
// private method -[NSWindow _setNeedsDisplayInRect:]. Our BaseWindow
// implementation of that method is augmented to let us ignore those calls
// using -[BaseWindow disable/enableSetNeedsDisplay].
static void ManipulateViewWithoutNeedingDisplay(NSView* aView,
                                                void (^aCallback)()) {
  BaseWindow* win = nil;
  if ([[aView window] isKindOfClass:[BaseWindow class]]) {
    win = (BaseWindow*)[aView window];
  }
  [win disableSetNeedsDisplay];
  aCallback();
  [win enableSetNeedsDisplay];
}

BaseWindow* LocalWindowPresenter::Window() const { return mOwner->mWindow; }

void LocalWindowPresenter::SetTitle(const nsAString& aTitle) {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  BaseWindow* window = Window();
  const nsString& strTitle = PromiseFlatString(aTitle);
  const unichar* uniTitle = reinterpret_cast<const unichar*>(strTitle.get());
  NSString* title = [NSString stringWithCharacters:uniTitle
                                            length:strTitle.Length()];
  if (window.drawsContentsIntoWindowFrame) {
    // Don't cause invalidations when the title isn't displayed.
    [window disableSetNeedsDisplay];
    [window setTitle:title];
    [window enableSetNeedsDisplay];
  } else {
    [window setTitle:title];
  }

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void LocalWindowPresenter::SetFrameTopLeftPoint(NSPoint aPoint) {
  [Window() setFrameTopLeftPoint:aPoint];
}

void LocalWindowPresenter::SetFrame(NSRect aFrame) {
  [Window() setFrame:aFrame display:YES];
}

void LocalWindowPresenter::SetCustomTitlebar(bool aState) {
  Window().drawsContentsIntoWindowFrame = aState;
}

void LocalWindowPresenter::SetDraggableRegion(
    const LayoutDeviceIntRegion& aRegion) {
  // mChildView returns YES from mouseDownCanMoveWindow, so we need to put
  // NSViews that return NO from mouseDownCanMoveWindow in the places that
  // shouldn't be draggable. We can't do it the other way round because
  // returning YES from mouseDownCanMoveWindow doesn't have any effect if
  // there's a superview that returns NO.
  ChildView* childView = mOwner->mChildView;
  LayoutDeviceIntRegion nonDraggable;
  nonDraggable.Sub(
      LayoutDeviceIntRect(0, 0, mOwner->mBounds.width, mOwner->mBounds.height),
      aRegion);

  __block bool changed = false;

  // Suppress calls to setNeedsDisplay during NSView geometry changes.
  ManipulateViewWithoutNeedingDisplay(childView, ^() {
    changed = mOwner->mNonDraggableRegion.UpdateRegion(
        nonDraggable, *mOwner, childView.nonDraggableViewsContainer, ^() {
          return [[NonDraggableView alloc] initWithFrame:NSZeroRect];
        });
  });

  if (changed) {
    // Trigger an update to the window server. This will call
    // mouseDownCanMoveWindow.
    // Doing this manually is only necessary because we're suppressing
    // setNeedsDisplay calls above.
    [[childView window] setMovableByWindowBackground:NO];
    [[childView window] setMovableByWindowBackground:YES];
  }
}

void LocalWindowPresenter::SetCursor(const nsIWidget::Cursor& aCursor) {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  bool forceUpdate = mOwner->mUpdateCursor;
  mOwner->mUpdateCursor = false;
  if (mOwner->mCustomCursorAllowed &&
      NS_SUCCEEDED([MOZDynamicCursor.sharedInstance
            setCustomCursor:aCursor
          widgetScaleFactor:mOwner->BackingScaleFactor()
                forceUpdate:forceUpdate])) {
    return;
  }

  [MOZDynamicCursor.sharedInstance setNonCustomCursor:aCursor];

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void LocalWindowPresenter::WillShow() {
  // If we had set the activationPolicy to accessory, then right now we won't
  // have a dock icon. Make sure that we undo that and show a dock icon now
  // that we're going to show a window.
  if (NSApp.activationPolicy != NSApplicationActivationPolicyRegular) {
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    PR_SetEnv("MOZ_APP_NO_DOCK=");
  }
}

void LocalWindowPresenter::OrderFront(bool aActivate) {
  if (aActivate) {
    [Window() makeKeyAndOrderFront:nil];
  } else {
    [Window() orderFront:nil];
  }
}

void LocalWindowPresenter::OrderOut() { [Window() orderOut:nil]; }

void LocalWindowPresenter::BringToFront() {
  BaseWindow* window = Window();
  if (window.isMiniaturized) {
    [window deminiaturize:nil];
  }
  [window makeKeyAndOrderFront:nil];
  // AppKit will not make a window key while its application is inactive, so
  // the call above cannot honour Raise::Yes from the background, and the
  // cooperative -activate is refused for a background application. Reaching
  // here already means BrowsingContext::CanFocusCheck granted the raise.
  if (StaticPrefs::mozilla_widget_raise_on_setfocus_AtStartup() &&
      !NSApp.isActive) {
    [NSApp activateIgnoringOtherApps:YES];
  }
}

CALayer* LocalWindowPresenter::DisplayLayer() const {
  return [mOwner->mChildView pixelHostingView].layer;
}
