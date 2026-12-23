# For the Xcode 26 Macs only: takes the few iOS 27 lines out of the working copy (Duo crease, limited island, one widget size)
import re
S='ios/DossierTap/'
def sub(p,*prs):
    t=open(S+p).read()
    for a,b in prs:
        t,n=re.subn(a,b,t,flags=re.S); assert n,(p,a)
    open(S+p,'w').write(t)
sub('Sources/Fold.swift',(r"        if #available\(iOS 27\.1, \*\) \{\n            guard.*?\n        \}\n",""),(r"        if #available\(iOS 27\.1, \*\) \{\n            modifier.*?else \{\n            self\n        \}","        self"),(r"@available\(iOS 27\.1, \*\)\nprivate struct SideBars.*",""))
sub('LiveWidget/WorkoutLiveActivity.swift',(r"        if #available\(iOS 27, \*\) \{.*?else \{\n(.*?\n)        \}\n",r"\1"),(r"@available\(iOS 27, \*\)\nprivate struct LimitedCompactTime.*?\n\}\n",""))
sub('LiveWidget/DossierWidgets.swift',(r"        if #available\(iOS 27\.0, \*\) \{[^\n]*\n",""),(r"var families: \[WidgetFamily\] =","let families: [WidgetFamily] ="))
