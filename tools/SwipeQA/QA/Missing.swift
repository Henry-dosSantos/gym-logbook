import XCTest
final class Missing:XCTestCase {
 @MainActor func testSheet(){
 let a=XCUIApplication()
 a.launchArguments=["missing"]; a.launch();sleep(2)
 let warm=a.buttons["Warm-up"]
 warm.tap()
 let log=a.buttons["Log warm-up"]
 XCTAssertTrue(log.waitForExistence(timeout:5))
 log.tap()
 XCTAssertTrue(log.exists)
 let field=a.textFields["Weight in lb"]
 field.tap();field.typeText("95")
 sleep(1)
 let t=XCTAttachment(screenshot:a.screenshot());t.name="keyboard";t.lifetime = .keepAlways;add(t)
 a.buttons["Cancel warm-up"].tap()
 warm.tap()
 XCTAssertTrue(log.waitForExistence(timeout:5))
 let close=a.buttons["Cancel warm-up"]
 close.tap()
 a.buttons["Log set"].press(forDuration:0.8)
 a.buttons["Log as warm-up"].firstMatch.tap()
 XCTAssertTrue(log.waitForExistence(timeout:5))
 }
}
