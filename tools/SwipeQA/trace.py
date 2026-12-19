from pathlib import Path
import datetime
p=Path('Sources/AppModel.swift')
s=p.read_text().replace('let text = logFile?.load()', 'let savedText = logFile?.load()')
log=''.join((datetime.date(2026,12,16)-datetime.timedelta(days=i)).strftime('%m/%d/%y')+'\nPush\nBench Press-180-5/170-6/\nSquat-200-5/\nLeg Press-210-6/\n\n' for i in reversed(range(180)))
p.write_text(s.replace('var prefs = Prefs()', 'let text = CommandLine.arguments.contains("relaunch") ? savedText : '+repr(log).replace("'",'"')+'\n        var prefs = Prefs()').replace('self.prefs = prefs','prefs.tutorialSeen=true; self.prefs = prefs',1))
p=Path('Sources/DossierApp.swift')
s=p.read_text().replace('RestNotifications.observe(model)','Trace.shared.start(); if CommandLine.arguments.contains("training") && !model.inWorkout {model.start("Push")}; RestNotifications.observe(model)').replace('origin = touch.location','auditMark("down"); origin = touch.location').replace('let dx = pan.location','auditMark("pan"+String(pan.state.rawValue)); let dx = pan.location').replace('controls.frames = $0','auditMark("frames"); controls.frames = $0').replace('        content\n            .offset','        let _ = auditMark("motion")\n        content\n            .offset')
s=s.replace('startIndex = selectedIndex','Trace.shared.moving = selectedViewController?.view; startIndex = selectedIndex')
s=s.replace("        route.tab = tab\n", "        auditMark(\"tapSelect\"); route.tab = tab\n").replace("self.transition = nil","auditMark(\"settled\"); self.transition = nil")
p.write_text(s+"""
func auditMark(_ label:String){Trace.shared.rows += String(CACurrentMediaTime())+" "+label+"\\n"}
final class Trace:NSObject {
 static let shared=Trace()
 weak var moving:UIView?
 var rows=""
 func start(){
 let link=CADisplayLink(target:self,selector:#selector(frame));link.add(to:.main,forMode:.common)
 Timer.scheduledTimer(withTimeInterval:0.6,repeats:true){_ in
 let url=URL.documentsDirectory.appending(path:(CommandLine.arguments.dropFirst().first ?? "normal")+".trace")
 try? self.rows.write(to:url,atomically:true,encoding:.utf8)
 }
 }
 @objc func frame(){auditMark("frame"); if let v=moving,let layer=v.layer.presentation(),abs(layer.transform.m41)>0.5 {auditMark("movement");moving=nil}}
}
""")
for name in ['HistoryScreen','ProgressScreen','HomeView']:
 p=Path('Sources/'+name+'.swift')
 p.write_text(p.read_text().replace('var body: some View {','var body: some View {\n        let _ = auditMark("'+name+'")',1))
p=Path('Sources/DossierApp.swift')
s='import DossierCore\n'+p.read_text().replace('Trace.shared.start();','''Trace.shared.start()
                    let mode = (CommandLine.arguments.dropFirst().first ?? "normal")
                    let migrated = try! JSONDecoder().decode(Prefs.self, from: Data(#"{"hideWarmups":true,"units":"lb","exerciseUnits":{"bench":"lb"}}"#.utf8))
                    precondition(migrated.warmupSeconds == 60 && migrated.automaticOrder && !migrated.powerlifter && migrated.exerciseUnits["bench"] == "lb")
                    if mode == "training" || mode == "missing" {
                        model.setWarmupSeconds(60)
                        model.start("Push",first:"Bench Press")
                        if mode == "missing" {model.draft = SetInput(weight:nil,reps:8)}
                    }
                    if mode == "evidence" || mode == "completion" {
                        let rows = ["RDLs","Leg Press","Leg Curls"].map { PlannedExercise(name:$0,sets:[SetInput(weight:.number(180),reps:6)]) }
                        try! model.savePlan(PlannedWorkout(date:model.todayDate,dayName:"Push",exercises:rows))
                        if mode == "completion" {
                            model.start("Push",first:"RDLs")
                            model.logDraft()
                            model.select("Leg Curls")
                            model.logDraft()
                            precondition(model.workoutSteps.map { model.key($0.name) } == ["rdls","leg curls","leg press"])
                            precondition(model.workoutNextName == "Leg Press")
                        }
                    }
                    if mode == "oldest" {route.progressExercise = "Bench Press"}
                    ''')
p.write_text(s)
p=Path('Sources/ProgressScreen.swift')
p.write_text(p.read_text().replace('.navigationTitle(name)','.navigationTitle(name)').replace('.padding(.bottom, screen.margin)\n            }\n        }\n        .background(Theme.background)\n        .navigationTitle(name)', '''.padding(.bottom, screen.margin)
            }
            .defaultScrollAnchor(CommandLine.arguments.contains("oldest") ? .bottom : .top)
        }
        .background(Theme.background)
        .navigationTitle(name)'''))
