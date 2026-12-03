/* -*- Mode: C++; tab-width: 2; indent-tabs-mode: nil; c-basic-offset: 2 -*- */
/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#include "RemoteWindowPresenter.h"

#import <QuartzCore/QuartzCore.h>

#include "mozilla/AutoRestore.h"
#include "mozilla/Logging.h"
#include "mozilla/ToString.h"
#include "nsChildView.h"
#include "nsCocoaUtils.h"
#include "nsIWidgetListener.h"
#include "nsThreadUtils.h"

#include "nsObjCExceptions.h"

using namespace mozilla;
using namespace mozilla::widget;

static LazyLogModule sRemoteWindowLog("RemoteCocoaWindow");
#define REMOTE_LOG(...) \
  MOZ_LOG(sRemoteWindowLog, LogLevel::Debug, (__VA_ARGS__))

// Private CoreAnimation API for showing a layer tree in another process, which
// displays it with a CALayerHost. Chromium relies on the same API, with the
// same connection call. (_CGSDefaultConnection jumps straight to
// CGSMainConnectionID on macOS 26.)
extern "C" uint32_t CGSMainConnectionID(void);
@interface CAContext : NSObject
+ (instancetype)contextWithCGSConnection:(uint32_t)aConnectionId
                                 options:(NSDictionary*)aOptions;
@property(readonly) uint32_t contextId;
@property(retain) CALayer* layer;
@end

// Stands in for the off-screen PixelHostingView of a remote window: displaying
// the remote root layer runs the main thread CoreAnimation work.
@interface RemoteRootLayerDelegate : NSObject <CALayerDelegate> {
  ChildView* mChildView;  // [WEAK]
}
- (instancetype)initWithChildView:(ChildView*)aView;
- (void)clearChildView;
@end

@implementation RemoteRootLayerDelegate
- (instancetype)initWithChildView:(ChildView*)aView {
  if ((self = [super init])) {
    mChildView = aView;
  }
  return self;
}

- (void)clearChildView {
  mChildView = nil;
}

- (void)displayLayer:(CALayer*)aLayer {
  MOZ_LOG(sRemoteWindowLog, LogLevel::Verbose, ("displayLayer"));
  [mChildView updateRootCALayer];
}

- (id<CAAction>)actionForLayer:(CALayer*)aLayer forKey:(NSString*)aKey {
  return (id<CAAction>)[NSNull null];
}
@end

@implementation RemoteToolbarWindow

- (void)remoteOrder:(BOOL)aShow activate:(BOOL)aActivate {
  if ([self.delegate isKindOfClass:[WindowDelegate class]]) {
    if (nsCocoaWindow* geckoWindow =
            static_cast<WindowDelegate*>(self.delegate).geckoWidget) {
      static_cast<RemoteWindowPresenter*>(geckoWindow->Presenter())
          ->OrderRequested(aShow, aActivate);
    }
  }
}

- (BOOL)isVisibleOrBeingShown {
  return self.remoteVisible || self.isBeingShown;
}

- (BOOL)isVisible {
  return self.remoteVisible;
}

- (BOOL)isKeyWindow {
  return self.remoteKey;
}

- (BOOL)isMainWindow {
  return self.remoteKey;
}

- (NSWindowOcclusionState)occlusionState {
  return self.remoteVisible && !self.remoteOccluded
             ? NSWindowOcclusionStateVisible
             : 0;
}

- (void)orderWindow:(NSWindowOrderingMode)aPlace relativeTo:(NSInteger)aOther {
  [self remoteOrder:aPlace != NSWindowOut activate:NO];
}

- (void)orderFront:(id)aSender {
  [self remoteOrder:YES activate:NO];
}

- (void)orderFrontRegardless {
  [self remoteOrder:YES activate:NO];
}

- (void)orderOut:(id)aSender {
  [self remoteOrder:NO activate:NO];
}

- (void)makeKeyAndOrderFront:(id)aSender {
  [self remoteOrder:YES activate:YES];
}

- (void)makeKeyWindow {
  [self remoteOrder:self.remoteVisible activate:YES];
}

- (void)makeMainWindow {
}

@end

already_AddRefed<nsIWidget> mozilla::widget::CreateRemoteTopLevelWindow(
    RemoteNativeWindow* aNativeWindow) {
  RefPtr<nsCocoaWindow> window = new nsCocoaWindow();
  window->SetPresenter(
      std::make_unique<RemoteWindowPresenter>(window.get(), aNativeWindow));
  return window.forget();
}

RemoteWindowPresenter::RemoteWindowPresenter(nsCocoaWindow* aOwner,
                                             RemoteNativeWindow* aNativeWindow)
    : LocalWindowPresenter(aOwner), mNativeWindow(aNativeWindow) {}

RemoteWindowPresenter::~RemoteWindowPresenter() { Detach(); }

RemoteToolbarWindow* RemoteWindowPresenter::RemoteWindow() const {
  return static_cast<RemoteToolbarWindow*>(mOwner->mWindow);
}

Class RemoteWindowPresenter::WindowClass(Class aDefault) {
  // Taskbar Tab windows are top-level windows with a titlebar.
  MOZ_ASSERT(aDefault == [ToolbarWindow class]);
  return [RemoteToolbarWindow class];
}

RemoteWindowStyle RemoteWindowPresenter::CurrentStyle() const {
  RemoteToolbarWindow* window = RemoteWindow();
  RemoteWindowStyle style;
  style.mStyleMask = window.styleMask;
  style.mTitlebarAppearsTransparent = window.titlebarAppearsTransparent;
  style.mTitleHidden = window.titleVisibility == NSWindowTitleHidden;
  style.mDrawsContentsIntoWindowFrame = window.drawsContentsIntoWindowFrame;
  return style;
}

void RemoteWindowPresenter::Attach() {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  ChildView* childView = mOwner->mChildView;
  MOZ_ASSERT(mNativeWindow && RemoteWindow() && childView);

  CALayer* contentRoot = childView.rootCALayer;
  [contentRoot removeFromSuperlayer];

  // A CALayerHost doesn't pass its view's flip on to the hosted layer tree, so
  // flip the geometry here, as PixelHostingView's backing layer would be. This
  // only affects where sublayers go; their contents still draw the right way
  // up.
  mRootLayer = [[CALayer layer] retain];
  mRootLayer.anchorPoint = CGPointZero;
  mRootLayer.position = CGPointZero;
  mRootLayer.contentsGravity = kCAGravityTopLeft;
  mRootLayer.masksToBounds = YES;
  mRootLayer.geometryFlipped = YES;
  mRootLayerDelegate =
      [[RemoteRootLayerDelegate alloc] initWithChildView:childView];
  mRootLayer.delegate = mRootLayerDelegate;
  [mRootLayer addSublayer:contentRoot];
  UpdateRootLayerBounds();

  CAContext* context = [CAContext contextWithCGSConnection:CGSMainConnectionID()
                                                   options:@{}];
  context.layer = mRootLayer;
  mLayerContext = [context retain];

  mLastFrame = nsCocoaUtils::CocoaRectToGeckoRect(RemoteWindow().frame);
  mLastStyle = CurrentStyle();
  REMOTE_LOG("[%p] Attach frame=%s context=%u", mOwner,
             ToString(mLastFrame).c_str(), context.contextId);
  mNativeWindow->Attach(this, mLastFrame, mLastStyle, context.contextId);

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void RemoteWindowPresenter::Detach() {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  if (!mNativeWindow) {
    return;
  }
  REMOTE_LOG("[%p] Detach", mOwner);
  RefPtr<RemoteNativeWindow> nativeWindow = std::move(mNativeWindow);
  nativeWindow->Detach();

  [(RemoteRootLayerDelegate*)mRootLayerDelegate clearChildView];
  [(CAContext*)mLayerContext setLayer:nil];
  [mLayerContext release];
  mLayerContext = nil;
  mRootLayer.delegate = nil;
  [mRootLayer release];
  mRootLayer = nil;
  [mRootLayerDelegate release];
  mRootLayerDelegate = nil;

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void RemoteWindowPresenter::UpdateRootLayerBounds() {
  if (!mRootLayer || !RemoteWindow()) {
    return;
  }
  NSSize size = RemoteWindow().childViewFrameRectForCurrentBounds.size;
  mRootLayer.bounds = CGRectMake(0, 0, size.width, size.height);
}

void RemoteWindowPresenter::SetTitle(const nsAString& aTitle) {
  LocalWindowPresenter::SetTitle(aTitle);
  if (mNativeWindow) {
    mNativeWindow->SetTitle(aTitle);
  }
}

void RemoteWindowPresenter::SetFrameTopLeftPoint(NSPoint aPoint) {
  LocalWindowPresenter::SetFrameTopLeftPoint(aPoint);
  FrameChanged();
}

void RemoteWindowPresenter::SetFrame(NSRect aFrame) {
  LocalWindowPresenter::SetFrame(aFrame);
  FrameChanged();
}

void RemoteWindowPresenter::FrameChanged() {
  UpdateRootLayerBounds();
  if (!mRootLayer || !RemoteWindow() || mApplyingRemoteFrame) {
    return;
  }
  DesktopIntRect frame =
      nsCocoaUtils::CocoaRectToGeckoRect(RemoteWindow().frame);
  if (frame == mLastFrame) {
    return;
  }
  mLastFrame = frame;
  REMOTE_LOG("[%p] SetFrame %s", mOwner, ToString(frame).c_str());
  mNativeWindow->SetFrame(frame);
}

void RemoteWindowPresenter::StyleChanged() {
  if (!mRootLayer || !RemoteWindow()) {
    return;
  }
  RemoteWindowStyle style = CurrentStyle();
  if (style == mLastStyle) {
    return;
  }
  mLastStyle = style;
  mNativeWindow->SetStyle(style);
  UpdateRootLayerBounds();
}

void RemoteWindowPresenter::SetCustomTitlebar(bool aState) {
  LocalWindowPresenter::SetCustomTitlebar(aState);
  StyleChanged();
}

void RemoteWindowPresenter::SetDraggableRegion(
    const LayoutDeviceIntRegion& aRegion) {
  // The ChildView's mouse handling reads the mirror's non-draggable region.
  LocalWindowPresenter::SetDraggableRegion(aRegion);
  if (mNativeWindow && !aRegion.IsEqual(mLastDraggableRegion)) {
    mLastDraggableRegion = aRegion;
    mNativeWindow->SetDraggableRegion(aRegion);
  }
}

void RemoteWindowPresenter::SetCursor(const nsIWidget::Cursor& aCursor) {
  if (mNativeWindow) {
    mNativeWindow->SetCursor(aCursor.mDefaultCursor);
  }
}

void RemoteWindowPresenter::OrderFront(bool aActivate) {
  OrderRequested(true, aActivate);
}

void RemoteWindowPresenter::OrderOut() { OrderRequested(false, false); }

void RemoteWindowPresenter::BringToFront() { OrderRequested(true, true); }

void RemoteWindowPresenter::OrderRequested(bool aShow, bool aActivate) {
  RemoteToolbarWindow* window = RemoteWindow();
  if (!mNativeWindow || !window) {
    return;
  }
  bool changed = window.remoteVisible != aShow;
  window.remoteVisible = aShow;
  REMOTE_LOG("[%p] Show show=%d activate=%d", mOwner, aShow, aActivate);
  if (aShow) {
    StyleChanged();
    FrameChanged();
  }
  mNativeWindow->Show(aShow, aActivate);
  if (changed) {
    // AppKit reports occlusion changes asynchronously; so do we.
    NS_DispatchToCurrentThread(
        NewRunnableMethod("nsCocoaWindow::DispatchOcclusionEvent", mOwner,
                          &nsCocoaWindow::DispatchOcclusionEvent));
  }
}

void RemoteWindowPresenter::RemoteFrameChanged(const DesktopIntRect& aFrame) {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  RemoteToolbarWindow* window = RemoteWindow();
  if (!window) {
    return;
  }
  mLastFrame = aFrame;
  REMOTE_LOG("[%p] RemoteFrameChanged %s", mOwner, ToString(aFrame).c_str());
  NSRect frame = nsCocoaUtils::GeckoRectToCocoaRect(aFrame);
  NSRect oldFrame = window.frame;
  if (NSEqualRects(frame, oldFrame)) {
    return;
  }

  AutoRestore<bool> applying(mApplyingRemoteFrame);
  mApplyingRemoteFrame = true;
  [window setFrame:frame display:NO];

  // In case AppKit didn't notify us about the frame change of a window that
  // isn't on screen.
  if (mOwner->mBounds != nsCocoaUtils::CocoaRectToGeckoRectDevPix(
                             window.frame, mOwner->BackingScaleFactor())) {
    if (NSEqualSizes(frame.size, oldFrame.size)) {
      mOwner->ReportMoveEvent();
    } else {
      mOwner->CocoaWindowDidResize();
    }
  }

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void RemoteWindowPresenter::RemoteOcclusionChanged(bool aOccluded) {
  RemoteToolbarWindow* window = RemoteWindow();
  if (!window || window.remoteOccluded == aOccluded) {
    return;
  }
  window.remoteOccluded = aOccluded;
  REMOTE_LOG("[%p] RemoteOcclusionChanged %d", mOwner, aOccluded);
  mOwner->DispatchOcclusionEvent();
}

void RemoteWindowPresenter::RemoteKeyStateChanged(bool aIsKey) {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  RemoteToolbarWindow* window = RemoteWindow();
  if (!window || window.remoteKey == aIsKey) {
    return;
  }
  window.remoteKey = aIsKey;
  REMOTE_LOG("[%p] RemoteKeyStateChanged %d", mOwner, aIsKey);

  // Run the same observers as for a window that is on screen; the window map
  // turns these into Gecko activation events.
  RefPtr<nsCocoaWindow> kungFuDeathGrip(mOwner);
  NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
  if (aIsKey) {
    [center postNotificationName:NSWindowDidBecomeKeyNotification
                          object:window];
    [center postNotificationName:NSWindowDidBecomeMainNotification
                          object:window];
  } else {
    [center postNotificationName:NSWindowDidResignKeyNotification
                          object:window];
    [center postNotificationName:NSWindowDidResignMainNotification
                          object:window];
  }
  mOwner->DispatchOcclusionEvent();

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void RemoteWindowPresenter::RemoteCloseRequested() {
  if (nsIWidgetListener* listener = mOwner->GetWidgetListener()) {
    listener->RequestWindowClose(mOwner);
  }
}

void RemoteWindowPresenter::RemoteLiveResizeChanged(bool aInLiveResize) {
  if (aInLiveResize) {
    mOwner->NotifyLiveResizeStarted();
  } else {
    mOwner->NotifyLiveResizeStopped();
  }
}

void RemoteWindowPresenter::RemoteInputEvent(CGEventRef aEvent,
                                             CGPoint aWindowPoint) {
  NS_OBJC_BEGIN_TRY_IGNORE_BLOCK;

  RemoteToolbarWindow* window = RemoteWindow();
  if (!window || !mOwner->mChildView) {
    return;
  }

  CGEventType type = CGEventGetType(aEvent);
  bool isKeyEvent = type == kCGEventKeyDown || type == kCGEventKeyUp ||
                    type == kCGEventFlagsChanged;
  if (!isKeyEvent) {
    // Place the event relative to our frame, which can lag behind the remote
    // window's frame, and drop the remote process's window number.
    NSPoint screenPoint = nsCocoaUtils::ConvertPointToScreen(
        window, NSPointFromCGPoint(aWindowPoint));
    CGEventSetLocation(
        aEvent, CGPointMake(screenPoint.x,
                            nsCocoaUtils::FlippedScreenY(screenPoint.y)));
    CGEventSetIntegerValueField(aEvent, kCGMouseEventWindowUnderMousePointer,
                                0);
    CGEventSetIntegerValueField(
        aEvent, kCGMouseEventWindowUnderMousePointerThatCanHandleThisEvent, 0);
  }

  NSEvent* event = [NSEvent eventWithCGEvent:aEvent];
  if (!event) {
    return;
  }

  RefPtr<nsCocoaWindow> kungFuDeathGrip(mOwner);
  ChildView* view = [[mOwner->mChildView retain] autorelease];
  switch (event.type) {
    case NSEventTypeLeftMouseDown:
      [view mouseDown:event];
      break;
    case NSEventTypeLeftMouseUp:
      [view mouseUp:event];
      break;
    case NSEventTypeLeftMouseDragged:
      [view mouseDragged:event];
      break;
    case NSEventTypeRightMouseDown:
      [view rightMouseDown:event];
      break;
    case NSEventTypeRightMouseUp:
      [view rightMouseUp:event];
      break;
    case NSEventTypeRightMouseDragged:
      [view rightMouseDragged:event];
      break;
    case NSEventTypeOtherMouseDown:
      [view otherMouseDown:event];
      break;
    case NSEventTypeOtherMouseUp:
      [view otherMouseUp:event];
      break;
    case NSEventTypeOtherMouseDragged:
      [view otherMouseDragged:event];
      break;
    case NSEventTypeMouseMoved:
      // ChildViewMouseTracker finds windows by asking the window server what
      // is under the mouse, which never finds a window that isn't on screen.
      ChildViewMouseTracker::sWindowUnderMouse = window;
      ChildViewMouseTracker::ReEvaluateMouseEnterState(event);
      [ChildViewMouseTracker::sLastMouseEventView handleMouseMoved:event];
      break;
    case NSEventTypeScrollWheel:
      [view scrollWheel:event];
      break;
    case NSEventTypeMagnify:
      [view magnifyWithEvent:event];
      break;
    case NSEventTypeSmartMagnify:
      [view smartMagnifyWithEvent:event];
      break;
    case NSEventTypeRotate:
      [view rotateWithEvent:event];
      break;
    case NSEventTypeSwipe:
      [view swipeWithEvent:event];
      break;
    case NSEventTypeKeyDown:
      if (!(event.modifierFlags & NSEventModifierFlagCommand) ||
          ![view performKeyEquivalent:event]) {
        [view keyDown:event];
      }
      break;
    case NSEventTypeKeyUp:
      [view keyUp:event];
      break;
    case NSEventTypeFlagsChanged:
      [view flagsChanged:event];
      break;
    default:
      break;
  }

  NS_OBJC_END_TRY_IGNORE_BLOCK;
}

void RemoteWindowPresenter::RemoteMouseExited() {
  if (ChildViewMouseTracker::sWindowUnderMouse == RemoteWindow()) {
    ChildViewMouseTracker::sWindowUnderMouse = nil;
    ChildViewMouseTracker::ReEvaluateMouseEnterState(nil);
  }
}

void RemoteWindowPresenter::RemoteDisconnected() {
  Detach();
  NS_DispatchToCurrentThread(NS_NewRunnableFunction(
      "RemoteWindowPresenter::RemoteDisconnected", [owner = RefPtr{mOwner}] {
        if (nsIWidgetListener* listener = owner->GetWidgetListener()) {
          listener->RequestWindowClose(owner);
        }
      }));
}
