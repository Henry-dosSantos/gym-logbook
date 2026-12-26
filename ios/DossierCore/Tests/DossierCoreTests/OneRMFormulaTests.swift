import XCTest
@testable import DossierCore

/// Each formula checked against its published equation, worked out by hand for 200 lb.
final class OneRMFormulaTests: XCTestCase {
    func testPublishedEquations() {
        // Brzycki: w × 36 / (37 − r). 200 × 36 / 32 = 225.
        XCTAssertEqual(OneRMFormula.brzycki.estimate(200, 5)!, 225, accuracy: 0.001)
        // Epley: w × (1 + r / 30). 200 × (1 + 10/30) = 266.667.
        XCTAssertEqual(OneRMFormula.epley.estimate(200, 10)!, 266.6667, accuracy: 0.001)
        // Wathan: 100w / (48.8 + 53.8 e^(−0.075 r)). r = 8: e^(−0.6) = 0.548812; 100×200 / 78.32607 = 255.343.
        XCTAssertEqual(OneRMFormula.wathan.estimate(200, 8)!, 255.343, accuracy: 0.01)
        XCTAssertEqual(OneRMFormula.wathan.estimate(200, 8)!, estimate1RM(200, 8)!, accuracy: 0.0001)
        // Mayhew: 100w / (52.2 + 41.9 e^(−0.055 r)). r = 12: e^(−0.66) = 0.516851; 100×200 / 73.85604 = 270.797.
        XCTAssertEqual(OneRMFormula.mayhew.estimate(200, 12)!, 270.797, accuracy: 0.01)
        // O'Conner: w × (1 + 0.025 r). 200 × 1.3 = 260.
        XCTAssertEqual(OneRMFormula.oconner.estimate(200, 12)!, 260, accuracy: 0.001)
        // Lombardi: w × r^0.10. 16^0.1 = 1.319508; × 200 = 263.902.
        XCTAssertEqual(OneRMFormula.lombardi.estimate(200, 16)!, 263.902, accuracy: 0.01)
        // Lander: 100w / (101.3 − 2.67123 r). r = 5: 87.94385; 20000 / 87.94385 = 227.418.
        XCTAssertEqual(OneRMFormula.lander.estimate(200, 5)!, 227.418, accuracy: 0.01)
    }

    func testASingleIsTheWeightItself() {
        for f in OneRMFormula.allCases { XCTAssertEqual(f.estimate(315, 1), 315, f.title) }
    }

    func testWhereTheFormulasStop() {
        XCTAssertNil(OneRMFormula.brzycki.estimate(100, 37))
        XCTAssertNil(OneRMFormula.lander.estimate(100, 38))
        XCTAssertNotNil(OneRMFormula.lander.estimate(100, 37))
        for f in OneRMFormula.allCases {
            XCTAssertNil(f.estimate(0, 5), f.title)
            XCTAssertNil(f.estimate(100, 0), f.title)
        }
    }

    func testRecommendedByRepRange() {
        XCTAssertNil(OneRMFormula.recommended(reps: 1))
        XCTAssertEqual((2...5).map { OneRMFormula.recommended(reps: $0) }, Array(repeating: .brzycki, count: 4))
        XCTAssertEqual((6...10).map { OneRMFormula.recommended(reps: $0) }, Array(repeating: .epley, count: 5))
        XCTAssertEqual(OneRMFormula.recommended(reps: 11), .mayhew)
        XCTAssertEqual(OneRMFormula.recommended(reps: 15), .mayhew)
        XCTAssertEqual(OneRMFormula.recommended(reps: 25), .mayhew)
    }

    func testWeightForRepsRunsTheEstimateBackwards() {
        for f in OneRMFormula.allCases {
            for reps in 1...15 {
                let max = f.estimate(185, reps)!
                XCTAssertEqual(f.weight(forOneRM: max, reps: reps)!, 185, accuracy: 1e-9, "\(f.title) \(reps)")
            }
            XCTAssertEqual(f.weight(forOneRM: 300, reps: 1), 300, f.title)
            XCTAssertNil(f.weight(forOneRM: 0, reps: 5), f.title)
            XCTAssertNil(f.weight(forOneRM: 300, reps: 0), f.title)
            // More reps, less weight, all the way to 15.
            let row = (1...15).map { f.weight(forOneRM: 300, reps: $0)! }
            XCTAssertEqual(row, row.sorted(by: >), f.title)
        }
        // Epley: 1RM / (1 + r/30). 300 / (1 + 10/30) = 225.
        XCTAssertEqual(OneRMFormula.epley.weight(forOneRM: 300, reps: 10)!, 225, accuracy: 1e-9)
        XCTAssertNil(OneRMFormula.brzycki.weight(forOneRM: 300, reps: 37))
    }

    func testLoadableWeights() {
        // 205 for 5 is 230.6 by Brzycki.
        let row = (1...15).map { OneRMFormula.brzycki.loadable(typed: 205, typedReps: 5, reps: $0, step: 5)! }
        XCTAssertEqual(row, [230, 225, 220, 210, 205, 200, 190, 185, 180, 175, 165, 160, 155, 145, 140])
        XCTAssertEqual(OneRMFormula.epley.loadable(typed: 100, typedReps: 8, reps: 1, step: 2.5), 127.5)
        XCTAssertEqual(loadableStep("kg each"), 2.5)
        XCTAssertEqual(loadableStep("lb"), 5)
        XCTAssertNil(OneRMFormula.brzycki.loadable(typed: 100, typedReps: 40, reps: 1, step: 5))
        XCTAssertNil(OneRMFormula.epley.loadable(typed: 0, typedReps: 5, reps: 5, step: 5))
    }

    func testRoundingKeepsTheOrder() {
        for f in OneRMFormula.allCases {
            for typed in [3.0, 12, 37.5, 101, 207, 502.5] {
                for reps in 1...15 {
                    let row = (1...15).map { f.loadable(typed: typed, typedReps: reps, reps: $0, step: 5)! }
                    XCTAssertEqual(row, row.sorted(by: >), "\(f.title) \(typed) \(reps)")
                    XCTAssertEqual(row[reps - 1], typed)
                }
            }
        }
    }
}
