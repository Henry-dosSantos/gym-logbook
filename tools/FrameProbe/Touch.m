// Temporary test code: a finger made up inside the app itself. Never in a build.
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
typedef void *HID;
@interface UITouch (Probe)
- (void)setWindow:(UIWindow *)w; - (void)setView:(UIView *)v; - (void)setGestureView:(UIView *)v; - (void)setTapCount:(NSUInteger)n;
- (void)setTimestamp:(NSTimeInterval)t; - (void)setPhase:(UITouchPhase)p; - (void)_setLocationInWindow:(CGPoint)p resetPrevious:(BOOL)r;
- (void)_setIsFirstTouchForView:(BOOL)f; - (void)_setIsTapToClick:(BOOL)f; - (void)_setHidEvent:(HID)e;
@end
@interface UIEvent (Probe)
- (void)_clearTouches; - (void)_addTouch:(UITouch *)t forDelayedDelivery:(BOOL)d; - (void)_setHIDEvent:(HID)e; - (void)_setTimestamp:(NSTimeInterval)t;
@end
@interface UIApplication (Probe)
- (UIEvent *)_touchesEvent;
@end
static HID hid(CGPoint p, BOOL down) {
    static HID (*hand)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
    static HID (*fing)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, double, double, double, double, double, Boolean, Boolean, uint32_t);
    static void (*set)(HID, uint32_t, CFIndex); static void (*app)(HID, HID, uint32_t);
    if (!hand) { void *k = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
        hand = dlsym(k, "IOHIDEventCreateDigitizerEvent"); fing = dlsym(k, "IOHIDEventCreateDigitizerFingerEventWithQuality");
        set = dlsym(k, "IOHIDEventSetIntegerValue"); app = dlsym(k, "IOHIDEventAppendEvent"); }
    if (!hand || !fing || !set || !app) return NULL;
    uint64_t t = mach_absolute_time();
    HID h = hand(NULL, t, 3, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, down, 0); set(h, 0xB0019, 1);
    HID f = fing(NULL, t, 1, 2, 3, p.x, p.y, 0, 0, 0, 5, 5, 1, 1, 1, down, down, 0); set(f, 0xB0019, 1);
    app(h, f, 0); CFRelease(f); return h;
}
void probeTouch(int phase, double x, double y) {
    static UITouch *touch; static UIWindow *window; CGPoint p = CGPointMake(x, y); NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (phase == 0) {
        window = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) if ([s isKindOfClass:UIWindowScene.class]) window = ((UIWindowScene *)s).keyWindow ?: ((UIWindowScene *)s).windows.firstObject;
        touch = [UITouch new]; UIView *hit = [window hitTest:p withEvent:nil];
        [touch setWindow:window]; [touch setTapCount:1]; [touch _setLocationInWindow:p resetPrevious:YES]; [touch setView:hit];
        if ([touch respondsToSelector:@selector(setGestureView:)]) [touch setGestureView:hit];
        if ([touch respondsToSelector:@selector(_setIsFirstTouchForView:)]) [touch _setIsFirstTouchForView:YES];
        if ([touch respondsToSelector:@selector(_setIsTapToClick:)]) [touch _setIsTapToClick:YES];
    } else [touch _setLocationInWindow:p resetPrevious:NO];
    [touch setPhase:phase == 0 ? UITouchPhaseBegan : phase == 1 ? UITouchPhaseMoved : UITouchPhaseEnded]; [touch setTimestamp:now];
    HID e = hid(p, phase != 2); UIEvent *event = [UIApplication.sharedApplication _touchesEvent];
    [event _clearTouches]; if (e) { [touch _setHidEvent:e]; [event _setHIDEvent:e]; }
    if ([event respondsToSelector:@selector(_setTimestamp:)]) [event _setTimestamp:now];
    [event _addTouch:touch forDelayedDelivery:NO]; [UIApplication.sharedApplication sendEvent:event];
    if (e) CFRelease(e);
}
