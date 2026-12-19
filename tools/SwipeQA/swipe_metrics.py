from pathlib import Path
from statistics import median
def metrics(path):
 events=[(float(t)*1000,k) for t,k in map(str.split,path.read_text().splitlines())]
 first=[];drag=[];release=[];recognition=[];motion=[];taps=[];last=None;active=False;end=tapEnd=0
 for t,k in events:
  if k=='down':down=t
  if k=='pan1':
   active=True
   pending=True
   recognition.append(t-down)
  if k=='movement' and pending:
   motion.append(t-down)
   pending=False
  if k in ['pan3','pan4']:
   active=False
   end=t+320
  if k=='tapSelect':tapEnd=t+320
  if k=='frame':
   if last:
    if active:
     drag.append(t-last)
     if len(recognition)==1:first.append(t-last)
    elif t<end:release.append(t-last)
    elif t<tapEnd:taps.append(t-last)
   last=t
 def p95(data):return sorted(data)[int(.95*len(data))] if data else 0
 if not drag:return len(taps),p95(taps)
 return len(recognition),len(motion),median(recognition),median(motion),max(first),p95(drag),max(drag),p95(release),sum(x>33.34 for x in drag)
for name in ['normal','training','detail','taps']:
 for folder in ['baseline10','swipe11','swipe12']:
  path=Path(folder,name+'.trace')
  if path.exists():print(path,*[round(v,1) for v in metrics(path)])
# Columns (swipe modes): swipes, movements, median touch-down->recognition ms, median touch-down->first movement ms,
# first-swipe max frame gap ms, tracking p95 ms, tracking max ms, release p95 ms, tracking gaps > 33.34 ms.
# "taps" mode: tab taps, tap-response frame p95 ms.
