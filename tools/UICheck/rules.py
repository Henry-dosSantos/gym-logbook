#!/usr/bin/env python3
"""UI mistakes that have been reported and fixed once, looked for in the app's source so they cannot come back.

    python3 tools/UICheck/rules.py

Runs in CI in a second, with no simulator. What only shows in motion is the launch tour's job (tools/LaunchTour).
"""
import json, re, sys
from pathlib import Path

root = Path(__file__).resolve().parents[2] / "ios/DossierTap/Sources"
found = []

# (what is wrong, pattern, {file: how many are right there})
RULES = [
    ("interactive glass in scrolling content bulges when a scroll starts on it, then snaps back: use plain glass with "
     ".glassPress (Theme.swift, GlassPress). Only the top bars' buttons keep it",
     r"\.interactive\(\)", {"WorkoutView.swift": 5, "SettingsScreen.swift": 1}),
    ("system sheets, alerts and menus are not used: cardCover and ConfirmCard (CardCover.swift), "
     "optionsMenu and GrowingMenu (MenuMotion.swift)",
     r"\.(sheet|alert|contextMenu|confirmationDialog|popover|actionSheet)\s*[({]|(?<![\w.])Menu\s*[({]",
     {"ShakeReport.swift": 1}),  # the mail composer
    ("nothing is cut off with \"...\": let text wrap, or shrink it with minimumScaleFactor",
     r"\.truncationMode", {}),
    ("an exercise name does not fit a short card's title line beside its button: put it in the card, on lines of its own",
     r"SheetCard\(title: (properName\(|[\w.]*[nN]ame\b)", {}),
    ("every card closes the same way: CardBar, the X at the left and Done at the right only where something is saved",
     r'Button\("(Close|Cancel)"\) \{ dismiss\(\) \}',
     {"SummarySheet.swift": 1}),  # the finish summary keeps its Close
    ("no disclosure arrows on things that open", r'"chevron\.(right|forward)"',
     {"HistoryScreen.swift": 1, "IncomingPreview.swift": 1, "AwayCard.swift": 1, "GoalSheet.swift": 1, "WorkoutEditor.swift": 1}),  # next month, next week
    ("things come and go as in Moves.swift (Henry's pick of Apple's way, 2026-12-30): Theme.change, .grow, .unfold, .slide "
     "or .rolls. A plain fade is only for Reduce Motion, which Theme.transition sees to",
     r"\.transition\(.*\.opacity|\.combined\(with: \.opacity\)|[?:] \.opacity\b|\.contentTransition\(\.(opacity|interpolate)\)"
     r"|\.blurReplace|: AnyTransition = \.opacity",
     {"Theme.swift": 1}),  # Theme.transition itself
    ("gone since Henry's pick of Apple's way (2026-12-30): Theme.change for .sweep and .roll, .changes(with:) for .swept, "
     ".fills for .spreads, and .rolls takes only the words",
     r"Theme\.(sweep|roll\b|lines)|\.(swept|spreads)\(|\.rolls\(.*\b(past|room):", {}),
    ("an edge that runs over a thing that stands still is a slide show's wipe (Henry, 2026-12-30): .unfold for what the page "
     "makes room for, .change or .grow in place. .uncover only for what lies under something that moves off it",
     r"Theme\.uncover\(|\.uncovered\(", {"SwipeToDelete.swift": 1, "NoteDeleteSwipe.swift": 1, "CardCover.swift": 1}),
    ("whole pages do not push each other up, down or aside like slides (Henry, 2026-12-30): Theme.settle in place, .over and "
     ".under for a step deeper, .turnsPage for pages in an order",
     r"Theme\.(onward|swap)\b|\.transition\(Theme\.slide\(\.(trailing|top)\)|\.offset\(y: \d{3,}\)\)", {}),
    ("nothing shrinks to a point or grows out of one (Henry, 2026-12-30): Theme.grow or .grown(on), which fade it over the "
     "last of its size",
     r"\.scale\(scale: 0?\.[0-4]|scaleEffect\(.*(?:[?:] *0(?:\.[0-4]\d*)? *[:,)]|max\(0\.0)",
     {"Moves.swift": 1}),  # Theme.grow itself, once nothing of it is seen
    ("one movement in and another out breaks as soon as it is turned round half way (Log set, Undo, Log set): the same both "
     "ways. Left are buttons that a drag uncovers, or that wait under a card",
     r"\.asymmetric\(", {"NoteDeleteSwipe.swift": 1, "SwipeToDelete.swift": 1, "ProgressScreen.swift": 1}),
    ("a number that can go down too rolls the way it goes: .contentTransition(.digits(words)) (Moves.swift). "
     ".numericText() alone rolls up on every minus. Left are clocks that only run one way, typing, dates and words",
     r"\.numericText\((countsDown: \w+)?\)",
     {"CardioClock.swift": 1, "Controls.swift": 1, "Cooldown.swift": 1, "HomeView.swift": 1, "ProgressScreen.swift": 2,
      "RestTimer.swift": 1, "SummarySheet.swift": 1}),
    ("the x of every search field is ClearButton (Controls.swift): one look, one movement, 44 points to touch",
     r"xmark\.circle\.fill", {"Controls.swift": 1}),
    ("a haptic made as it is needed comes late, the Taptic Engine is still waking up: Haptics.tick, .lightTap or .hold "
     "(Haptics.swift), which stay ready",
     r"FeedbackGenerator\(.*\)\.", {}),
    ("a press moves every button by the same few points: PressScale (Theme.swift), by way of .press, .fluid or .glassPress. "
     "By one share of the width a wide button lurches and a small one hardly answers (Henry, 2026-12-30)",
     r"\.scaleEffect\(.*(?<!\w)(isPressed|pressed)\b.*\d\.\d", {}),
    ("the bright orange is too pale for words and symbols on white (2:1): Theme.accentInk",
     r"foregroundStyle\([^)]*(Theme\.(accent|warmup|timer)|LivePalette\.timer)\b", {}),
    ("white words on the bright orange can't be read in Light: give what stands on it Theme.onAccent",
     r"\bfill: Theme\.(accent|warmup|timer)\b(?!.*ink: Theme\.onAccent)", {}),
    ("a thin line in a pale color gets stronger under Increase Contrast: Theme.edge, .outline or .line(_:strong:)",
     r"\bstroke(Border)?\(.*Theme\.(text|ink|mid)\.opacity\(0\.[0-6]", {"Theme.swift": 2}),  # ContrastEdge, which asks itself
    ("one action, one icon (Icons.swift): timer for any rest, stopwatch for what is counted by time, line.3.horizontal.decrease "
     "to filter, chart.line.uptrend.xyaxis for progress, forward.end and backward.end to skip",
     r'"(hourglass|clock|slider\.horizontal\.3|chart\.xyaxis\.line|forward|(forward|backward)\.fill|flag\.fill)"', {}),
    ("the pencil changes a plan or a workout; square.and.pencil writes a note (Henry, 2026-12-21; Icons.swift)",
     r'"Edit[^"]*", (systemImage: )?"square\.and\.pencil"', {}),
    ("the app opens straight on its first screen: no logo or animation (Henry, 2026-12-27)", r"\b(IntroView|showIntro)\b", {}),
    ("a place or effort picked in a menu changes the page once the menu is back in its button (MenuPick.pick, "
     "MenuMotion.swift): done at the tap, working out the page again holds the menu still",
     r"\bmodel\.(setPlace|chooseEffort)\((?!entry)",
     {"HomeView.swift": 2, "WorkoutView.swift": 1, "PlaceFinder.swift": 1}),  # in MenuPick.pick; no menu in PlaceFinder
    ("San Francisco spaces its letters for each size by itself: no spacing set by hand", r"\.(tracking|kerning)\(", {}),
    ("words on screen have a curly apostrophe (\u2019) and one ellipsis character (\u2026), as iOS itself writes them",
     r"\"(?:[^\"\\]|\\.)*[A-Za-z)]'[a-z]|[A-Za-z]\.\.\.\"", {"RestSpeech.swift": 1}),  # the old defaults, as they were saved
]

# Dark/Light and the choices in Settings do fade: Henry's pick on 2026-12-26, over the rule above. No circle that opens,
# no pill that slides.
def body(name, start, end):
    text = (root / name).read_text(encoding="utf-8")
    at = text.find(start)
    return text[at:text.find(end, at)] if at >= 0 else ""

if not body("Theme.swift", "enum AppearanceFade", "\n}\n") or "GiveWay" in body("Theme.swift", "enum AppearanceFade", "\n}\n"):
    found.append("Theme.swift: Dark and Light fade into each other, as Apple's own Settings does: no circle that opens")
for name, start in (("Controls.swift", "struct SettingsCard<"), ("SettingsScreen.swift", "struct QuickTile<")):
    if ".environment(\\.choicesFade, true)" not in body(name, start, "\n}\n"):
        found.append(f"{name}: the choices in Settings fade: {start[7:-1]} needs .environment(\\.choicesFade, true)")

# Views on the pages of Today, History, Progress and Settings. Those pages stay alive behind the Workout tab.
PAGES = ["HomeView", "DayPeek", "HistoryScreen", "HistorySearch", "ProgressScreen", "SettingsScreen"]
for name in PAGES:
    for i, l in enumerate((root / f"{name}.swift").read_text(encoding="utf-8").splitlines(), 1):
        if re.search(r"@(EnvironmentObject|ObservedObject)\b.*\bAppModel\b", l):
            found.append(f"{name}.swift:{i}: this view is drawn again for every logged set while its page is hidden: "
                         "use @PageModel (PageModel.swift)")

# Where a button stands, kept as a page's own state: as the button moved, the whole page was worked out again for every
# frame (Progress, its pin button beside the search that folds). Keep it in a class nobody observes.
for name in PAGES:
    text = (root / f"{name}.swift").read_text(encoding="utf-8")
    for i, l in enumerate(text.splitlines(), 1):
        hit = re.search(r"onGeometryChange\(for: CG\w+\??\.self\).*\.frame\(in:.*action: \{ (\w+) = ", l)
        if hit and re.search(rf"@State[^\n]*\bvar {hit[1]}\b", text):
            found.append(f"{name}.swift:{i}: `{hit[1]}` is state of the page and changes with every frame its view moves: "
                         "keep it in a class that is not observed (see ProgressDrag)")

for path in sorted(root.rglob("*.swift")):
    lines = [re.sub(r"(^|\s)//.*", "", l) for l in path.read_text(encoding="utf-8").splitlines()]
    for why, pattern, allowed in RULES:
        hits = [i for i, l in enumerate(lines, 1) if re.search(pattern, l)]
        if len(hits) > allowed.get(path.name, 0):
            found.append(f"{path.name}:{','.join(map(str, hits))}: {len(hits)} found, "
                         f"{allowed.get(path.name, 0)} allowed: {why}")
    # A page that hides the system bar and leaves its title large (the default): pulled down at the top and let go,
    # Settings came to rest 52 pt too low, the height of that title, and then jumped up in one frame.
    for i, l in enumerate(lines):
        if re.search(r"\.toolbar(Visibility)?\(.*\.hidden.*for: \.navigationBar\)", l) and not re.search(
                r"\.navigationBarTitleDisplayMode\(\.inline\)", "\n".join(lines[max(0, i - 4):i + 5])):
            found.append(f"{path.name}:{i + 1}: a hidden bar with a large title still keeps the title's room when the page "
                         "is pulled down: add .navigationBarTitleDisplayMode(.inline) beside it")
    # A lifted row's frame read inside its own scaleEffect comes out scaled: the rows made 3% too much room for it and
    # moved again once the drop was saved.
    for i, l in enumerate(lines):
        if re.match(r"\s*\.onGeometryChange\(for: CGRect\.self\).*\.frame\(in: \.named", l):
            indent = len(l) - len(l.lstrip())
            for after in lines[i + 1:]:
                if after.strip() and len(after) - len(after.lstrip()) < indent:
                    break
                if re.match(r"\s{%d}\.scaleEffect" % indent, after):
                    found.append(f"{path.name}:{i + 1}: this frame is read inside the scaleEffect below it and grows "
                                 "with it: read it after")
                    break
    # An `.animation(_, value:)` inside a `.transaction` that clears the animation overrules it: sliding the chart's
    # period started a new roll for every date, all on top of each other.
    for i, l in enumerate(lines):
        if re.match(r"\s*\.transaction \{.*animation = nil", l) and re.match(
                r"\s*\.animation\(", next((b for b in reversed(lines[:i]) if b.strip()), "")):
            found.append(f"{path.name}:{i + 1}: this .transaction comes after an .animation, which overrules it: put it "
                         "before")
    # Glass in a `GlassEffectContainer` is drawn by the container, which passes over an opacity set around one piece:
    # while logging, the calculator and chart hidden that way stood over the gym's icon and Note.
    for i, l in enumerate(lines):
        if m := re.match(r"(\s*)\.glassEffect\(", l):
            for after in lines[i + 1:]:
                if after.strip() and not after.startswith(m[1] + "."):
                    break
                if after.startswith(m[1] + ".opacity("):
                    found.append(f"{path.name}:{i + 1}: glass stays in sight under an .opacity set around it: fade what "
                                 "is on it, and give it .identity when hidden")
                    break
    # A page that fills the screen shares out its height, and a name with no height of its own is cut to one line.
    for i, l in enumerate(lines):
        if re.match(r"\s*nameLayout \{", l):
            name = "\n".join(lines[i + 1:i + 6]).split("Spacer(")[0]
            if "fixedSize(horizontal: false, vertical: true)" not in name:
                found.append(f"{path.name}:{i + 1}: a long exercise name here can be cut off with \"...\": give it "
                             ".fixedSize(horizontal: false, vertical: true)")
    # Small pictures of a layout in Settings: their text is drawn at 8 pt on purpose and never holds a real name.
    if path.name == "FinishedLayoutPreview.swift":
        continue
    for i, l in enumerate(lines, 1):
        # A long exercise name fills two or three lines too ("Seated Dumbbell Overhead Shoulder Pre...").
        if re.search(r"\.lineLimit\([2-9]\)|\.lineLimit\([^)]*: [2-9]\)", l) and not re.search(
                r"minimumScaleFactor", "\n".join(lines[max(0, i - 4):i + 4])):
            found.append(f"{path.name}:{i}: a limit of a few lines with no way to shrink cuts a long name off with "
                         "\"...\": add minimumScaleFactor")
        if ".lineLimit(1)" in l:
            near = "\n".join(lines[max(0, i - 6):i + 5])
            if not re.search(r"minimumScaleFactor|fixedSize|ViewThatFits", near):
                found.append(f"{path.name}:{i}: one line with no way to shrink cuts long text off with \"...\": add "
                             "minimumScaleFactor, or allow more lines")

# Size given to a button from outside is room for its picture, and a touch in that room did nothing: a 36 point circle in a
# 44 point frame, a word in a tall one. The size goes on the label, or the style reaches further (`touchable`).
for path in sorted(root.rglob("*.swift")):
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, l in enumerate(lines):
        if re.match(r"\s*\.buttonStyle\(\.(press|fluid|plain)\)", l):
            indent = l[:len(l) - len(l.lstrip())]
            for j in range(i + 1, len(lines)):
                if not lines[j].startswith(indent + ".") and not lines[j].startswith(indent + " "):
                    break
                if re.match(re.escape(indent) + r"\.(frame\(.*minHeight|contentShape\()", lines[j]):
                    found.append(f"{path.name}:{j + 1}: this makes the button's place larger and leaves its touch as small "
                                 "as before: put it on the label, before .contentShape")

# One hold or drag calls a stepper's closures many times while the row is not drawn again: a value read into a `let` as
# the row was drawn moved it a single step.
for path in sorted(root.rglob("*.swift")):
    text = path.read_text(encoding="utf-8")
    for call in re.finditer(r"(?<!struct )StepperRow\(", text):
        depth, end = 1, call.end()
        while depth and end < len(text):
            depth += {"(": 1, ")": -1}.get(text[end], 0)
            end += 1
        steps = text[call.start():end].partition("canDecrease:")[2]
        start = max(text.rfind("\n    }\n", 0, call.start()), 0)
        for name in set(re.findall(r"\blet (\w+)(?=\s*[:=])", text[start:call.start()])):
            if re.search(r"(?<!\.)\b" + name + r"\b", steps):
                line = text.count("\n", 0, call.start()) + 1
                found.append(f"{path.name}:{line}: this StepperRow steps from `{name}`, read as the row was drawn: a hold "
                             "or drag moves one step. Read the value inside its closures")

# `scene?.name = words(scene?.title)`: the right side reads what the left side is already changing, and Swift stops the app.
for path in sorted(root.rglob("*.swift")):
    for i, l in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        m = re.match(r"\s*((?:\w+\.)*\w+)\?\.[\w.?]+\s*(?:[-+*/]?=)(?!=)(.*)", l)
        if m and re.search(r"\b" + re.escape(m[1].split(".")[-1]) + r"\b[?!]?\.", m[2]):
            found.append(f"{path.name}:{i}: reads `{m[1]}` inside its own change, which stops the app: work it out on the "
                         "line before")

# Today's check stands out past the week's last day, and a ScrollView cuts at its own edge (Henry's Saturday, 2026-12-26).
for i, l in enumerate((root / "HomeView.swift").read_text(encoding="utf-8").splitlines(), 1):
    if re.match(r"\s*completedWorkout\(", l):
        after = "\n".join((root / "HomeView.swift").read_text(encoding="utf-8").splitlines()[i:i + 4])
        if ".padding(.horizontal, screen.margin)" not in after:
            found.append(f"HomeView.swift:{i}: the page's margin goes inside its ScrollView, or Saturday's check is cut off")

# Henry, 2026-12-26: the guided walkthrough is called a tutorial wherever it is named.
for path in sorted(root.rglob("*.swift")):
    for i, l in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if "matches(" not in l and not l.lstrip().startswith("//") and re.search(r'"[^"]*\b[Tt]our\b(?!\.\w)[^"\\]*"', l):
            found.append(f"{path.name}:{i}: say \"tutorial\", not \"tour\"")

# One word for one thing in what the app says (Apple's HIG, Writing: "Build language patterns"; Henry, 2026-12-31).
WORDS = [
    (r"\bRemove goal|[Tt]ap again to remove|[Tt]ake off \\\(|[Tt]aken off|[Tt]ake \\\(.*\) out of", "Delete is for what is gone for good, Remove for "
     "what only leaves a list or a plan"),
    (r"^Yes, ", "the button that confirms says what it does: Delete, not Yes"),
    (r"^Edit name$|^Rename day$", "a name is changed with Rename, a workout is a workout"),
    (r"^Ungroup$", "Separate undoes Combine; groups are the muscle groups"),
    (r"(?<!\.)\bsessions?\b(?!-)|\bbout\b(?![-.])", "say workout"),
    (r"personal record", "say personal best"),
    (r"WARM UP|[Ww]orking sets?\b", "warm-up has its hyphen, and the other sets are regular sets"),
    (r"^Submit$|tap Submit", "say Send"),
    (r"^Put this .* back\?", "the question uses its button's word: Restore"),
    (r"[Cc]ould not|[Cc]annot|[Pp]lease ", "say Couldn\u2019t or can\u2019t, and Try again without please"),
    (r"(?<!other )\b[Pp]hone\b|iPhone(\u2019|\\u\{2019\})s Settings|the Settings app", "say iPhone (Device.name) and iPhone Settings"),
    (r"\b[Pp]ick(s|ed|ing)?\b(?!\.)", "say choose"),
]
for path in sorted(root.rglob("*.swift")):
    for i, l in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if l.lstrip().startswith("//") or re.search(r"matches\(|Identifier\(|\bid: \"|\.id\(|scrollTo\(|return \"\w+\"$", l):
            continue
        for said in re.findall(r'"((?:[^"\\]|\\.)*)"', re.sub(r"\s//.*", "", l)):
            shown = re.sub(r"\\\([^()]*(?:\([^()]*\)[^()]*)*\)", "\\\\()", said)
            for wrong, why in WORDS:
                # What is shown has a capital or a space in it; the rest are names in the code and marks in the log.
                if re.search(r"[A-Z ]", shown.strip()) and re.search(wrong, shown):
                    found.append(f"{path.name}:{i}: \"{shown}\": {why}")

# The app opens from its own look: the asset is black for every iPhone (a Dark app never opens from white), a shade off
# for a Light one, and LaunchPicture paints what iOS keeps of it.
asset = json.loads((root.parent / "Resources/Assets.xcassets/LaunchBackground.colorset/Contents.json").read_text(encoding="utf-8"))
shades = {("dark" if c.get("appearances") else "light"): [int(c["color"]["components"][p], 0) for p in ("red", "green", "blue")]
          for c in asset["colors"]}
if shades != {"light": [6] * 3, "dark": [0] * 3}:
    found.append("LaunchBackground: 0x06 for a Light iPhone and 0x00 for a Dark one (LaunchPicture.level), never white")
if len(re.findall(r"\bLaunchPicture\.follow\(", (root / "DossierApp.swift").read_text(encoding="utf-8"))) != 3:
    found.append("DossierApp.swift: LaunchPicture follows the look on opening, on leaving and when it is picked")
if "LaunchPicture.follow(" not in (root / "AppRoute.swift").read_text(encoding="utf-8"):
    found.append("AppRoute.swift: LaunchPicture follows the look when the app is started in the background")

# The tab bar takes its room at the page's end with it: a page scrolled to its very end slipped down as its search opened.
for path in sorted(root.rglob("*.swift")):
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, l in enumerate(lines, 1):
        if "setTabBarHidden(" in l and "heldBottom =" not in "\n".join(lines[max(0, i - 3):i]):
            found.append(f"{path.name}:{i}: hide the tab bar only with the page's end held (`heldBottom`), or the page slips")

# Finish: the summary sets out first and the workout is finished on its way (`finishWorkout`). Done first, all of Today, the
# log's scans and the summary's own page were worked out before anything moved.
for path in sorted(root.glob("*.swift")):
    if path.name in ("DossierApp.swift", "WalkthroughSteps.swift"):
        continue
    for i, l in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if re.search(r"\bmodel\.finish\(", l):
            found.append(f"{path.name}:{i}: finish through the root's `finishWorkout`, so the summary starts to move at once")

# Log set and Undo, tapped in turn: both on one spring, the quicker one when taps follow fast (`UndoTaps.pace`), or the later
# tap's movement ends before the earlier one's.
for i, l in enumerate(body("WorkoutView.swift", "struct WorkoutView: View", "\nprivate struct ").splitlines(), 1):
    if re.search(r"withAnimation\(.*\bmodel\.(logDraft|undo|undoCardio|logCardio|leaveDrop|beginDrop)\(", l) and "undos.pace" not in l:
        found.append(f"WorkoutView.swift, {l.strip()}: Log set, Undo and Drop set all move on `undos.pace`")
# A highlight that travels between rows by matched geometry was in two rows at once when a set was logged and undone fast.
if "matchedGeometryEffect" in (root / "SetTable.swift").read_text(encoding="utf-8"):
    found.append("SetTable.swift: the highlight is one view that `SetStack` places, not one in each row")
# Every button shows that it is pressed, also on a quick tap (GlassPress and FlatPress in Theme.swift watch the finger; iOS
# holds a button's own state back for 0.15 s in a page that scrolls).
for path in sorted(root.rglob("*.swift")):
    text = path.read_text(encoding="utf-8")
    for style in re.finditer(r"^(?:private )?struct (\w+): ButtonStyle \{.*?^\}", text, re.M | re.S):
        if style[1] not in ("StillButtonStyle", "PadKeyStyle") and not re.search(
                r"GlassPress\(|FlatPress\(|TouchDown\(|GlassSquircleStyle\(", style[0]):
            found.append(f"{path.name}: {style[1]} shows no press: GlassPress for glass, .press for the rest (Theme.swift)")
# A pressed row turns gray (`PressLight`, Theme.swift). `.row` leaves that to its card, which must have `lightsRows(in:)`.
# And a button that only opens or closes something is not felt (Henry, 2026-12-30): no .fluid, no .felt().
for path in sorted(root.rglob("*.swift")):
    if path.name == "Theme.swift":
        continue
    text = path.read_text(encoding="utf-8")
    if re.search(r"buttonStyle\(\.row(\)|\(felt:)", text) and not re.search(r"\.lightsRows\(in:|\bSettingsCard\(", text):
        found.append(f"{path.name}: .row turns gray on its card, and no card here has .lightsRows(in:)")
    for only in re.finditer(r"Button(?:\([^\n{}]*\))? \{\s*(?:dismiss\(\)|(?:cover|\w+) = (?:true|\.\w+))\s*\}(?:(?!\bButton\b).)*?"
                            r"(\.buttonStyle\([^\n]*)", text, re.S):
        if ".fluid)" in only[1] or ".felt()" in only[1] or "felt: true" in only[1]:
            found.append(f"{path.name}:{text[:only.start(1)].count(chr(10)) + 1}: only opens or closes something, so it is not felt")
# What a finger lets go of goes on at the finger's speed: `.letGo(left:speed:)`, `RowPull.settle` or a spring that is given it.
for name in ("NameSwipe.swift", "WeekSwipe.swift", "LiftSwipe.swift"):
    if not re.search(r"\.letGo\(left:|initialVelocity:", (root / name).read_text(encoding="utf-8")):
        found.append(f"{name}: let go, it carries on at the finger's speed (.letGo)")
# The Watch has twins of these moves: the same both ways there too, and nothing from a point.
for i, l in enumerate((root.parent / "Watch/App/WatchRoot.swift").read_text(encoding="utf-8").splitlines(), 1):
    if re.search(r"\.asymmetric\(|\.scale\(scale: 0?\.[0-4]", l):
        found.append(f"WatchRoot.swift:{i}: come and go as `rolls` and `grow` there do")
    # Pages and the words beside the clock pushed each other away like slides (Henry, 2026-12-30).
    if re.search(r"\.offset\(.*\? 0 : -?\d{2,}\)|\.transition\(\.(offset|slide|push)", l):
        found.append(f"WatchRoot.swift:{i}: fades where it stands (`Pages`, `stands`, `rolls`), it does not slide away")

# Effort's choices (Henry, 2027-01-02): only the one picked is filled, never their button; taken off the page as they close,
# they came back with the old one filled; and worked out at each tap, the workout behind its card held the pill still.
editor = (root / "WorkoutEditor.swift").read_text(encoding="utf-8")
if "ChoiceStyle(on: open" in editor:
    found.append("WorkoutEditor.swift: the button that opens choices is not filled, only the choice picked is")
for name in ("WorkoutEditor.swift", "PlanEditor.swift"):
    text = (root / name).read_text(encoding="utf-8")
    if any(".unfolds(" not in text[m.start():m.start() + 500] for m in re.finditer(r"\bEffortChoices\(", text)):
        found.append(f"{name}: EffortChoices stays on the page and folds (.unfolds)")
if len(re.findall(r"model\.changeEffort\(", (root / "WorkoutView.swift").read_text(encoding="utf-8"))) != 1 or not re.search(
        r"effortPick\.pick\(new, after:.*\n.*model\.changeEffort\(", (root / "WorkoutView.swift").read_text(encoding="utf-8")):
    found.append("WorkoutView.swift: an effort tapped in the card goes through effortPick, not straight to the workout")

# What a hold, a swipe or a drag does can also be done by tapping something in sight (Apple, Human Interface Guidelines:
# Gestures, Accessibility, Context menus). Which one it is, for each file with such a gesture.
SEEN = {
    "HomeView.swift": r"\bDotsButton\(",  # the workout list; Today's name list has Edit list
    "PlanEditor.swift": r"\bDotsButton\(",
    "ProgressScreen.swift": r"\bDotsButton\(",
    "WorkoutEditor.swift": r"\bremoveButton\(",
    "ExercisePicker.swift": r'editing \? "Done" : "Edit"',
    "PlacesList.swift": r"\bnameButton\(",  # a tap on the place opens the same options
    "WorkoutView.swift": r'secondaryAction\("Delete"',  # a tap on a warm-up; an exercise is deleted from its list or its name's card
    "CardioLog.swift": r'accessibilityLabel\("Rename ',
    "SummarySheet.swift": r"",  # only on the finish summary: Continue workout and Edit workout have the button
}
for path in sorted(root.rglob("*.swift")):
    text = path.read_text(encoding="utf-8")
    if re.search(r"\.holdForOptions( \{|\()|\.holdForTrash\(|\b(SwipeToDelete|NoteDeleteSwipe|NameSwipeRow)\(id:|LongPressGesture\(|\.modifier\(SummarySwipeDelete",
                 text) and path.name != "SwipeToDelete.swift":
        if path.name not in SEEN:
            found.append(f"{path.name}: a hold or a swipe needs a button in sight that does the same, named in SEEN (rules.py)")
        elif not re.search(SEEN[path.name], text):
            found.append(f"{path.name}: the button that does what a hold or a swipe does is gone ({SEEN[path.name]})")

# Apple's HIG, Virtual keyboards: the return key says what it does. A field on several lines puts a new line in instead, and the
# log keeps a note on one: `noteTyping`, but for the report, which keeps its lines.
for path in sorted(root.rglob("*.swift")):
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, l in enumerate(lines):
        if re.search(r"\bTextField\(", l) and path.name != "ShakeReport.swift" and not re.search(
                r"searchTyping|namesTyping|noteTyping|submitLabel", "\n".join(lines[i:i + 18])):
            found.append(f"{path.name}:{i + 1}: say what Return does (.searchTyping, .namesTyping, .noteTyping or .submitLabel)")

# The workout's top bar goes compact in the middle of a flick. All of its row follows one number (`BarMorph`): something put
# in, taken out or animated by itself stopped the row halfway (Henry, 2027-01-01: the "Rest over" pill broke on a scroll).
workout = (root / "WorkoutView.swift").read_text(encoding="utf-8")
for part in ("barTools(", "barLeading(", "barRest(", "barDate(", "barTitle("):
    made = re.search(r"^    private func " + re.escape(part) + r".*?^    \}", workout, re.M | re.S)
    if not made:
        found.append(f"WorkoutView.swift: {part}...) is drawn from the numbers `BarMorph` hands it")
    elif re.search(r"\bif !?bar(Compact|HoldsTools)\b|\(.*\bbar(Compact|HoldsTools) \?(?! \.regular)", made[0]):
        found.append(f"WorkoutView.swift, {part}...): widths, gaps and sizes come from `open` and `tools`, not from barCompact or barHoldsTools")
if "BarMorph(" not in body("WorkoutView.swift", "private var morphBar", "\n    }\n"):
    found.append("WorkoutView.swift: the top bar's row is drawn by `BarMorph`")
if "onScrollGeometryChange(for: BarZone.self)" not in workout:
    found.append("WorkoutView.swift: the top bar folds and opens at two different heights (`BarZone`), or it turns round and round between them")
# A TimelineView keeps the size it had at its last second: what stands around it takes its room from something else.
if ".overlay {\n                    TimelineView" not in (root / "RestTimer.swift").read_text(encoding="utf-8"):
    found.append("RestTimer.swift: RestOverText's running time lies over a sample of it (+0:00), which has the room")

# A finger sliding over History's month moves the ring alone; the page follows once it lifts (Henry, 2027-01-02: "make it
# so that the card below does not change until the user releases their finger"). And what a day of the month looks like is not worked out from the whole log or split.
history = (root / "HistoryScreen.swift").read_text(encoding="utf-8")
pick = re.search(r"let pick = \{ \(point: CGPoint\) in\n(.*?)\n {12}\}\n", history, re.S)
if not pick or "finger.over(" not in pick[1] or re.search(r"\bselected = ", pick[1]):
    found.append("HistoryScreen.swift: a day crossed by a finger only moves the ring (finger.over), it does not set `selected`")
under = re.search(r"final class DayUnderFinger \{\n(.*?)\n\}\n", history, re.S)
if not under or re.search(r"Task|sleep|asyncAfter", under[1]) or history.count("show(") != 1 or "finger.lifted() { show(day) }" not in history:
    found.append("HistoryScreen.swift: the day under a finger is shown when the finger lifts, never after a wait")
for name in ("HistoryScreen.swift", "WorkoutEditor.swift"):
    if re.search(r"PageWay\(\)|\.turnsPage\(|\.turn\(", (root / name).read_text(encoding="utf-8")):
        found.append(f"{name}: pages side by side move as one strip (StripPages.swift): as two transitions a gap opens between them")
if "dayColorsShown?." in history:
    found.append("HistoryScreen.swift: read dayColorsShown once for the month, not for each day")
name = re.search(r"func comingName\(.*", history)
if not name or "savedPlan" in name[0]:
    found.append("HistoryScreen.swift: a coming day's name comes from plans.plan(on:), savedPlan works out all its sets")

# A layout is laid out again in the width it reports. One between the widths of two names broke the longer one over two lines as
# the exercise was swiped (Henry, 2027-01-01): report the wider one. Heights may go from one to the other.
for path in sorted(root.rglob("*.swift")):
    for i, l in enumerate(path.read_text(encoding="utf-8").splitlines()):
        if re.search(r"CGSize\(width: [^,]*\.width \+ \([^,]*\.width - [^,]*\.width\) \*", l):
            found.append(f"{path.name}:{i + 1}: words in a width on its way from one to another wrap: report the wider one (LiftLine)")

# A quick sideways swipe changes tabs wherever it starts, unless something there moves sideways itself (Henry, 2027-01-02: no
# swipe that began on History's calendar changed tabs). What is only held and slid over uses `holdsBeforePaging`.
MOVES = (r"SidewaysScrub|RowSwipe\(|swipesNames\(|liftSwipe\(|StripTouch\(|WeekSwipe|chartGestures\(|ScrollView\(\.horizontal"
         r"|A swipe across the card|if peek\.week|NoteDeleteSwipe")
for path in sorted(root.rglob("*.swift")):
    lines = path.read_text(encoding="utf-8").splitlines()
    for i, l in enumerate(lines):
        if ".reservesHorizontalDrag(" in l and not re.search(MOVES, "\n".join(lines[max(0, i - 50):i + 1])):
            found.append(f"{path.name}:{i + 1}: nothing here moves sideways, so a swipe must change tabs (holdsBeforePaging for a hold)")
if "reservesHorizontalDrag" in body("HistoryScreen.swift", "StripPages(strip: months", ".coachMark(.days)"):
    found.append("HistoryScreen.swift: a quick swipe on the month changes tabs (holdsBeforePaging)")

for f in found:
    print("UI RULE " + f)
print(f"{len(found)} UI rule problem(s)")
sys.exit(1 if found else 0)
