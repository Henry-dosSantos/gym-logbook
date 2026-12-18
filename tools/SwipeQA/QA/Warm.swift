import XCTest
final class Warm:XCTestCase {
 @MainActor func testWarm(){
 let a=XCUIApplication()
 a.launchArguments=["training"];a.launch();sleep(2)
 func snap(_ name:String){XCTContext.runActivity(named:name){ctx in let t=XCTAttachment(screenshot:a.screenshot()); t.lifetime = .keepAlways; t.name=name;ctx.add(t)}}
 snap("workout")
 let button=a.buttons["Warm-up"]
 XCTAssertTrue(button.waitForExistence(timeout:5))
 button.tap();sleep(2);snap("afterTap")
 if a.buttons["Log warm-up"].exists {
 a.buttons["Increase rest by 15 seconds"].tap()
 a.buttons["Log warm-up"].tap();sleep(2);snap("saved")
 } else if button.exists {
 a.buttons["Log set"].tap();button.tap();sleep(1);snap("duringRest")
 }
 }
}
