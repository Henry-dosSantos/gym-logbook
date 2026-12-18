import XCTest
final class Evidence:XCTestCase {
 @MainActor func testFlow(){
 let a=XCUIApplication()
 func snap(_ name:String){sleep(1);XCTContext.runActivity(named:name){ctx in let t=XCTAttachment(screenshot:a.screenshot()); t.lifetime = .keepAlways; t.name=name;ctx.add(t)}}
 func p(_ x:Double,_ y:Double)->XCUICoordinate {a.coordinate(withNormalizedOffset:.init(dx:x,dy:y))}
 a.launchArguments=["evidence"];a.launch(); sleep(2)
 a.buttons["Edit plan"].firstMatch.tap()
 snap("plan")
 let handle=a.descendants(matching:.any)["Move Leg Curls"].firstMatch
 if handle.exists {
 handle.coordinate(withNormalizedOffset: .init(dx:0.5,dy:0.5)).press(forDuration:0.8,thenDragTo:p(0.1,0.585),withVelocity:.init(rawValue:150),thenHoldForDuration:0.35)
 snap("reordered")
 }
 }
}
