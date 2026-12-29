import Foundation

enum RestStyle: String, CaseIterable, Codable, Sendable {
    case steps, lettering, week
}

/// Local coordinates. The right-facing rig is reflected as a unit for Lettering.
/// One unit in a bone is one source pixel of the walking illustration.
struct RestMotion: Equatable, Sendable {
    struct Point: Codable, Sendable {
        var x, y: Double
        init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
        static func + (a: Self, b: Self) -> Self { Self(a.x + b.x, a.y + b.y) }
        static func - (a: Self, b: Self) -> Self { Self(a.x - b.x, a.y - b.y) }
        static func * (a: Self, b: Double) -> Self { Self(a.x * b, a.y * b) }
        var length: Double { hypot(x, y) }
        var angle: Double { atan2(y, x) }
        func rotated(_ r: Double) -> Self { Self(x * cos(r) - y * sin(r), x * sin(r) + y * cos(r)) }
    }

    struct Piece: Codable, Sendable {
        let layer, image: String
        let p: Point
        let angle, sx, sy: Double
    }

    let style: RestStyle
    var launchHeight = 50.0
    var tileGap = 4.0
    var saturday = 6
    var seam: Double { Double(saturday) * (360 + tileGap) / 7 - tileGap / 2 }
    var steps: Bool { style == .steps }
    var left: Bool { style == .lettering }
    static let duration = 4.8
    var floor: Double { steps ? 285 : left ? 166 : 0 }
    var top: Double { steps ? 126 : left ? floor : -launchHeight }
    var origin: Double { steps ? 123.16 : left ? 198 : seam - 840 * scale }
    var scale: Double { steps ? 0.1824 : left ? 0.162 : min(0.141, (seam - 170) / 840) }
    var unit: Double { scale / (steps ? 0.37 : 0.33) }
    var base: Double { steps ? 282 : 332 }
    var direction: Double { left ? -1 : 1 }

    func screen(_ p: Point) -> Point { Point(origin + direction * p.x * unit, floor + p.y * unit) }

    var stationHeights: [Int: Double] = [:]
    var touchdown: [Int: Double] = [:]
    var stations: [Int] {
        if steps { return [-169, -104, -41, 25, 90, 155, 219] }
        if left { return [-165, -103, -43, 23, 81, 123, 194] }
        return [-168, -104, -43, 25, 78, 124, 151]
    }

    var landing: [Double] {
        if steps { return [58,80,326,246] }
        if left { return [53,94,256,221] }
        // The far forepaw meets Saturday first. Both hind paws share
        // Thursday, with the near forepaw in the middle of Friday.
        let pitch = (360 + tileGap) / 7
        let friday = seam - pitch / 2
        let marks: [Double] = [friday - pitch - 4, friday - pitch + 4, friday + pitch, friday]
        return marks.map { ($0 - origin) / unit }
    }

    /// Support stations, in reading order along the walk, measured from the leading edge.
    /// Hold a station through stance. Transfer to the next one in swing only.
    private func foot(_ t: Double, _ leg: Int, _ target: Double) -> Point {
        let stations = self.stations
        func level(_ i: Int) -> Double {
            stationHeights[i] ?? (left && i == 123 ? 150.82 : top)
        }
        let front = leg >= 2
        let far = leg % 2 == 0
        let start = (front ? 2 : 0) + (far ? 0 : 1)
        let stride = far ? 2 : 1
        var x = Double(stations[start]), lift = 0.0
        var support = level(stations[start])
        for i in 0..<stride {
            let u = smooth((t - (far ? 0.04 : 0.58) - (front ? 0.17 : 0) - Double(i) * 1.05) / 0.50)
            let next = stations[start + 2 * (i + 1)]
            x = mix(x, Double(next), u)
            support = mix(support, level(next), u)
            lift += sin(.pi * u) * 29
        }
        let startX = (x - origin * direction - (left ? 360 : 0)) / unit
        let startY = (support - floor) / unit
        let up = front ? 1.87 : 2.14
        let down = (front ? 2.77 : 2.97) + (far ? 0.0 : 0.06)
        let u = smooth((t - up) / (down - up))
        let arc = sin(.pi * u)
        return Point(mix(startX, target, u) + arc * (front ? 56 : -49),
                     mix(startY, ((touchdown[leg] ?? floor) - floor) / unit, u) - lift)
    }

    func frame(at t: Double, breath: Double = 0, tail: Double = 0, ear: Double = 0, nose: Double = 0) -> [Piece] {
        var result = [Piece]()
        let ratio = scale / unit
        let art = steps ? "Step" : "Curl"
        func draw(_ layer: String, _ image: String, _ p: Point, _ r: Double = 0, _ x: Double = 1, _ y: Double = 1) {
            result.append(Piece(layer: layer, image: image, p: screen(p), angle: direction * r,
                                sx: direction * unit * x, sy: unit * y))
        }
        func curve(_ a: Double, _ b: Double) -> Double { smooth((t - a) / (b - a)) }
        func local(_ x: Double, _ y: Double) -> Point { Point(x, y - base) * ratio }
        let seat = curve(3.20, 3.94)
        let bow = curve(3.12, 3.95)
        let sleep = curve(3.83, 4.73)
        let roll = curve(3.09, 3.86)
        let hipEnd = steps ? local(298,153) : local(277,154)
        let shoulderEnd = steps ? local(719,159) : local(674,176)
        let pillow = left ? 15.2 / unit : 0
        let faceEnd = (steps ? local(931,128) : local(891,157)) - Point(0,pillow)
        let approach = (left ? 360 - origin : origin) / unit
        let stride = min(t / 1.84, 1)
        let distance = steps ? 220.0 : left ? 200 : 194
        let gather = curve(1.68,2.02)
        let spring = curve(2.02,2.23)
        let flight = min(1, max(0, (t - 2.18) / 0.69))
        let landing = curve(2.77,3.04) - curve(3.04,3.37)
        let back = curve(2.95,3.14) - curve(3.14,3.42)
        let walk = sin(t * .pi * 4 / 1.05) * 5 * (1 - gather)
        let rise = (top - floor) / unit
        let launchX = (-135 + stride * distance) / unit - approach
        let u = curve(2.02,3.12)
        let hipX = mix(launchX - 11 * gather, hipEnd.x - 14, u) + 14 * seat
        let hipY = rise * (1 - flight * flight * (2 - flight)) - 138 + walk + 40 * (gather - spring)
            - 4 * flight * (1 - flight) * 62 + back * 43
        let pitch = -0.29 * (curve(1.92,2.24) - curve(2.24,2.56))
            + (steps ? 0.67 : 0.32) * (curve(2.39,2.78) - curve(2.78,3.06))
        let hip = Point(hipX, mix(hipY, hipEnd.y, seat))
        let chest = Point(mix(hipX + 159 * cos(pitch), shoulderEnd.x, bow),
                          mix(hipY + 159 * sin(pitch) + landing * 32 - back * 25 - 49 * curve(2.75,2.89) * (1 - curve(2.89,3.03)), shoulderEnd.y, bow))
        let axis = (chest - hip).angle
        let flex = (chest - hip).length / 164
        let fold = t >= 3.65
        let drape = t >= 3.76
        let down = t >= 4.08
        let airborne = sin(.pi * flight)
        let wag = sin(8 * t) * 0.15 + 0.32 * airborne
        let tailRoot = hip + Point(-22 - 32 * roll, -23 + 36 * roll).rotated(axis)

        let targets = self.landing
        func leg(_ i: Int) {
            let front = i >= 2
            let start = foot(t, i, targets[i])
            let tag = String(i)
            let socket = (front ? chest : hip) + Point(i % 2 == 0 ? 6 : -5, 1)
            let off = front ? 1.87 : 2.14
            let land = (front ? 2.77 : 2.97) + (i % 2 == 0 ? 0.0 : 0.06)
            let swing = curve(off, off + 0.22) - curve(land - 0.18, land)
            let reach = curve(2.38,2.75)
            let strideX = front ? 75 - 36 * reach : -96 + 85 * reach
            let free = socket + Point(strideX + (i % 2 == 0 ? 14 : -12), 88 + 52 * reach)
            let point = start + (free - start) * swing
            let ankle = point - Point(10,front ? 17 : 15)
            // Solve the elbow or stifle as a circle intersection. Keep the toe fixed,
            // including when a fully extended limb needs a few extra pixels of reach.
            let hock = front ? ankle : ankle - Point(23 + 19 * back,36 - 17 * back)
            let span = hock - socket
            let a = front ? 70.0 : 58.0
            let b = front ? 84.0 : 65.0
            let d = max(1, span.length)
            let along = min(d * 0.62, max(d * 0.32, (d*d + a*a - b*b) / (2*d)))
            let bend = min(53, sqrt(max(0, a*a - along*along))) * (front ? 1.0 : -1.0)
            let knee = socket + Point(along, bend).rotated(span.angle)
            func bone(_ name: String, _ from: Point, _ to: Point, _ rest: Point) {
                let line = to - from
                let length = line.length
                let width = min(1.06, length * 0.85 / abs(rest.x))
                let height = sqrt(max(0, length * length - pow(rest.x * width, 2))) / rest.y
                draw(tag + name, name, from, line.angle - Point(rest.x * width, rest.y * height).angle, width, height)
            }
            if front {
                bone("Arm", socket, knee, Point(-39,55))
                bone("Wrist", knee, ankle, Point(-33,75))
                draw(tag + "Paw","Paw",ankle)
            } else {
                bone("Thigh",socket,knee,Point(19,45))
                bone("Shin",knee,hock,Point(-38,51))
                bone("Hock",hock,ankle,Point(32,34))
                draw(tag + "Hind","Hind",ankle)
            }
        }
        if !fold { leg(0) }
        if !drape { leg(2) }
        if !fold { draw("Tail","Tail",tailRoot,axis + wag - 1.38 * roll) }
        if !down {
            draw("Coat","Coat",hip,axis,flex,1 - 0.16 * landing)
        } else {
            draw("Ribs",art + "Ribs",steps ? local(590,283) : local(597,332),0,ratio,ratio * (1 + 0.032 * breath))
        }
        if !fold {
            leg(1)
        } else {
            draw("Fold",art + "Fold", hipEnd + Point(0, -12 * (1 - seat)), -0.13 * (1 - seat),ratio,ratio)
            draw("Train",art + "Train",steps ? local(143,193) : local(175,220),
                 (steps ? 0.55 : 0.6) * (1 - roll) + tail * 0.055,ratio,ratio)
        }
        if !drape {
            leg(3)
        } else {
            let hang = curve(3.66,4.24)
            let elbow = steps ? local(719,222) : local(711,271)
            draw("Drape",art + "Drape",elbow - Point(0,24 * (1 - bow)), -1.04 * (1 - hang),ratio,ratio)
        }
        let nod = axis * 0.43 + 0.14 * gather - 0.15 * spring + 0.19 * sleep
        let neck = chest + Point(42,-42).rotated(axis * 0.6)
        let head = neck + (faceEnd - neck) * sleep
        if !down {
            draw("Head","Head",head - Point(13,0) * curve(3.78,4.08),nod)
            draw("Ear","Ear",head - Point(13,0) * curve(3.78,4.08) + Point(19,-36).rotated(nod),nod + wag * 0.3 + 0.31 * airborne)
        } else {
            let tip = -0.19 * (1 - sleep)
            draw("Face",art + "Face",head,tip,ratio,ratio)
            let flap = steps ? Point(29,-18) : Point(43,-7)
            let snout = steps ? Point(240,99) : Point(247,142)
            draw("Flop",art + "Flop",head + flap.rotated(tip) * ratio,tip + ear * 0.039,ratio,ratio)
            draw("Nose",art + "Nose",head + snout.rotated(tip) * ratio - Point(0,nose * 1.9),tip,ratio,ratio)
        }
        return result
    }
}

private func smooth(_ v: Double) -> Double {
    let x = min(1, max(0,v))
    return x * x * (3 - 2 * x)
}

private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
