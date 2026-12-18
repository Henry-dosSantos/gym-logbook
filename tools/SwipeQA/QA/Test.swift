import XCTest
final class Swipe: XCTestCase {
 @MainActor func testSwipe() {
 let a=XCUIApplication()
 for mode in ["normal","training","detail","taps"] {
 a.launchArguments=[mode]; a.launch(); sleep(2)
 func p(_ x:Double,_ y:Double)->XCUICoordinate {a.coordinate(withNormalizedOffset:.init(dx:x,dy:y))}
 if mode=="taps" {
 for x in [0.39,0.61,0.39,0.18,0.39,0.61,0.39,0.18] {p(x,0.925).tap()}
 sleep(2);continue
 }
 if mode=="detail" {p(0.61,0.92).tap();sleep(1);p(0.32,0.41).tap();sleep(1)}
 for i in 0..<2 {
 for (x,y,s) in [(0.83,0.18,180.0),(0.8,0.71,100),(0.8,0.15,1200),(0.15,0.8,190),(0.18,0.84,1100)] {
 p(x,mode=="detail" ? 0.79 : 0.58).press(forDuration:0.04,thenDragTo:p(y,mode=="detail" ? 0.79 : 0.58),withVelocity:.init(rawValue:s),thenHoldForDuration:s<300 ? 0.12 : 0)
 }
 if i==0 {XCTContext.runActivity(named:mode){ctx in let t=XCTAttachment(screenshot:a.screenshot()); t.lifetime = .keepAlways;ctx.add(t)}}
 }
 for x in [0.39,0.61,0.39,0.18] {p(x,0.925).tap()}
 sleep(1)
 }
 }
}
