import XCTest
final class Order:XCTestCase {
 @MainActor func testPlanAndLive(){
 let a=XCUIApplication()
 func snap(_ name:String){sleep(1);let t=XCTAttachment(screenshot:a.screenshot());t.name=name;t.lifetime = .keepAlways;add(t)}
 func p(_ x:Double,_ y:Double)->XCUICoordinate {a.coordinate(withNormalizedOffset:.init(dx:x,dy:y))}
 a.launchArguments=["evidence"];a.launch();sleep(2)
 a.buttons["Edit plan"].firstMatch.tap()
 sleep(1);a.buttons["Set 1 weight"].firstMatch.tap();snap("units")
 a.buttons["Done"].firstMatch.tap();sleep(2)
 p(0.5,0.83).tap();sleep(1);snap("logger")
 a.swipeUp();snap("rows")
 let curl=a.buttons.containing(NSPredicate(format:"label BEGINSWITH[c] 'Leg Curls'")).firstMatch
 let press=a.buttons.containing(NSPredicate(format:"label BEGINSWITH[c] 'Leg Press'")).firstMatch
 XCTAssertTrue(curl.exists && press.exists)
 if curl.exists && press.exists {
 curl.coordinate(withNormalizedOffset:.init(dx:0.4,dy:0.5)).press(forDuration:0.65,thenDragTo:press.coordinate(withNormalizedOffset:.init(dx:0.4,dy:0.1)),withVelocity:.init(rawValue:170),thenHoldForDuration:0.3)
 snap("manual")
 XCTAssertLessThan(curl.frame.midY,press.frame.midY)
 let rdl=a.buttons.containing(NSPredicate(format:"label BEGINSWITH[c] 'RDL'")).firstMatch
 XCTAssertTrue(a.buttons["RDLs"].exists)
 press.tap();snap("selection")
 XCTAssertTrue(a.buttons["Leg Press"].exists)
 }
 }
}
