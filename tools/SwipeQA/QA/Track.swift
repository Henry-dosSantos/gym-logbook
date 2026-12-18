import XCTest
final class Track:XCTestCase {
 @MainActor func testTracking(){
 let a=XCUIApplication()
 a.launchArguments=["training"];a.launch();sleep(3)
 func p(_ x:Double)->XCUICoordinate {a.coordinate(withNormalizedOffset:.init(dx:x,dy:0.58))}
 for (index,v) in [(0.83,0.18,180.0),(0.8,0.71,100),(0.8,0.15,1200),(0.15,0.8,190),(0.18,0.84,1100)].enumerated(){
 let (x,y,s)=v
 p(x).press(forDuration:0.04,thenDragTo:p(y),withVelocity:.init(rawValue:s),thenHoldForDuration:s<300 ? 0.12 : 0)
 sleep(1)
 let t=XCTAttachment(screenshot:a.screenshot()); t.lifetime = .keepAlways; t.name="swipe-\(index)";add(t)
 }
 }
}
