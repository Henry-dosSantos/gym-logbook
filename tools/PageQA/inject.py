# Adds the PageQA probe and seeded data to a throwaway copy of the sources (run from ios/DossierTap). Never committed
# into the app.
from pathlib import Path
import datetime

def edit(path, old, new, count=1):
    p = Path(path); s = p.read_text()
    assert old in s, (path, old)
    p.write_text(s.replace(old, new, count))

log = ''.join((datetime.date(2026, 12, 16) - datetime.timedelta(days=i)).strftime('%m/%d/%y')
              + '\nPush\nBench Press-180-5/170-6/\nSquat-200-5/\nLeg Press-210-6/\n\n' for i in reversed(range(120)))
edit('Sources/AppModel.swift', 'let text = logFile?.load()', 'let savedText = logFile?.load()')
edit('Sources/AppModel.swift', 'var prefs = Prefs()',
     'let text = CommandLine.arguments.contains("-pageQA") ? ' + repr(log).replace("'", '"') + ' : savedText\n        var prefs = Prefs()')
edit('Sources/AppModel.swift', 'self.prefs = prefs', 'if CommandLine.arguments.contains("-pageQA") { prefs.tutorialSeen = true }; self.prefs = prefs')
d = 'Sources/DossierApp.swift'
edit(d, 'RestNotifications.observe(model)',
     'if CommandLine.arguments.contains("training") && !model.inWorkout { model.start("Push") }; RestNotifications.observe(model)')
edit(d, '        to.transform = CGAffineTransform(translationX: shift, y: 0)\n        context.containerView.addSubview(to)',
     '        to.transform = CGAffineTransform(translationX: shift, y: 0)\n        context.containerView.addSubview(to)\n        PageProbe.shared.watch(to, "swipe")')
edit(d, '        page.transform = CGAffineTransform(translationX: shift, y: 0)\n',
     '        page.transform = CGAffineTransform(translationX: shift, y: 0)\n        PageProbe.shared.watch(page, "tap \\(from)->\\(to)")\n')
edit(d, '        interaction.settle(commit: commit, progress: progress, velocity: velocity, width: width)',
     '        PageProbe.shared.note("release \\(startIndex)->\\(startIndex + direction) travel=\\(Int(travel)) v=\\(Int(velocity)) commit=\\(commit) registered=\\(registered)")\n'
     '        interaction.settle(commit: commit, progress: progress, velocity: velocity, width: width)')
edit(d, '    func finishNow() {\n        guard let animator, animator.state == .active, animator.isRunning else { return }',
     '    func finishNow() {\n        guard let animator, animator.state == .active, animator.isRunning else { return }\n'
     '        PageProbe.shared.note("finishNow at \\(animator.fractionComplete)")')
edit(d, '        guard transition == nil, !settling, !barChanging, transitionCoordinator == nil else { return false }\n        // With no page',
     '        guard transition == nil, !settling, !barChanging, transitionCoordinator == nil else {\n'
     '            PageProbe.shared.note("drag refused settling=\\(settling) coordinator=\\(transitionCoordinator != nil) bar=\\(barChanging)")\n'
     '            return false\n        }\n        // With no page')

edit(d, '        animator.pauseAnimation()\n        animator.fractionComplete = fraction\n        self.animator = animator\n',
     '        animator.pauseAnimation()\n        animator.fractionComplete = fraction\n        self.animator = animator\n'
     '        PageProbe.shared.note("start interactive fraction=\\(fraction) pending=\\(pending != nil)")\n')
edit(d, '        if commit { context.finishInteractiveTransition() } else { context.cancelInteractiveTransition() }\n',
     '        PageProbe.shared.note("settle commit=\\(commit) progress=\\(progress) fc=\\(animator.fractionComplete) state=\\(animator.state.rawValue) running=\\(animator.isRunning) toTx=\\(slide?.offsets().map { Int($0.1) } ?? [])")\n'
     '        if commit { context.finishInteractiveTransition() } else { context.cancelInteractiveTransition() }\n')
edit(d, '        animator.addCompletion { [weak self] _ in\n            let success = !context.transitionWasCancelled',
     '        animator.addCompletion { [weak self] position in\n            PageProbe.shared.note("slide completion position=\\(position.rawValue)")\n            let success = !context.transitionWasCancelled')
edit(d, '    func update(_ progress: CGFloat) {\n', '    func update(_ progress: CGFloat) {\n        PageProbe.shared.note("update \\(progress) animator=\\(animator != nil)")\n')
edit(d, '            PageGesture.began()\n', '            PageGesture.began()\n            PageProbe.shared.note("began dx=\\(dx)")\n')
p = Path(d)
p.write_text(p.read_text() + '''
final class PageProbe: NSObject {
    static let shared = PageProbe()
    private weak var view: UIView?
    private var label = ""
    private var samples: [(Double, Double)] = []
    private var rows = ""
    private var link: CADisplayLink?
    func note(_ text: String) {
        rows += String(format: "%.3f ", CACurrentMediaTime()) + text + "\\n"
        save()
    }
    func watch(_ view: UIView, _ label: String) {
        flush()
        self.view = view
        self.label = label
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard let view else { return }
        let width = max(1, view.bounds.width)
        let x = Double((view.layer.presentation() ?? view.layer).affineTransform().tx / width)
        samples.append((link.timestamp, x))
        if samples.count > 3, samples.suffix(3).allSatisfy({ abs($0.1) < 0.0005 }) { flush() }
        if samples.count > 300 { flush() }
    }
    private func flush() {
        defer { samples = []; view = nil }
        guard let first = samples.first else { return }
        var steps: [Double] = []
        var gaps: [Double] = []
        for i in 1..<samples.count {
            steps.append(samples[i].1 - samples[i - 1].1)
            gaps.append(samples[i].0 - samples[i - 1].0)
        }
        let moving = steps.filter { abs($0) > 0.002 }.count
        let biggest = steps.map(abs).max() ?? 0
        let longest = gaps.max() ?? 0
        let list = samples.prefix(40).map { String(format: "%.2f", $0.1) }.joined(separator: " ")
        note(String(format: "slide %@ t0=%.3f start=%.2f moving=%d maxStep=%.2f maxGap=%.3f [%@]",
                    label, first.0, first.1, moving, biggest, longest, list))
    }
    private func save() {
        try? rows.write(to: URL.documentsDirectory.appending(path: "pageqa.log"), atomically: true, encoding: .utf8)
    }
}
''')
print("inject ok")
