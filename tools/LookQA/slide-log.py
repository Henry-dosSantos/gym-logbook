"""TEMPORARY, only for a test run: makes the app log every frame of a tab's slide, to tell a busy app from a slow recorder.

Changes DossierApp.swift in place on the CI Mac. Never commit its result.
"""
import sys

path = sys.argv[1]
text = open(path).read()
start = "        let animator = propertyAnimator(using: context)\n        let page = context.containerView.bounds\n"
layout = "        toView.layoutIfNeeded()\n        CalmFrame.run {\n"
for part in (start, layout):
    assert text.count(part) == 1, part
text = text.replace(start, start + "        let probe = SlideProbe(toView)\n")
text = text.replace(layout, "        toView.layoutIfNeeded()\n        probe.mark(\"laid out\")\n        CalmFrame.run {\n"
                    "            probe.mark(\"start\")\n")
text += '''
private final class SlideProbe: NSObject {
    private let begin = CACurrentMediaTime()
    private var lines: [String] = []
    private weak var page: UIView?
    private var link: CADisplayLink?

    init(_ page: UIView?) {
        self.page = page
        super.init()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    private var now: Int { Int((CACurrentMediaTime() - begin) * 1000) }
    func mark(_ name: String) { lines.append("[\\(name) \\(now)]") }

    @objc private func tick() {
        let at = page.map { Int(($0.layer.presentation() ?? $0.layer).affineTransform().tx) } ?? 0
        lines.append("\\(now):\\(at)")
        guard now > 900 else { return }
        link?.invalidate()
        NSLog("%@", "SLIDE " + lines.joined(separator: " "))
    }
}
'''
open(path, "w").write(text)
