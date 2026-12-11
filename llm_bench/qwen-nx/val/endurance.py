#!/usr/bin/env python3
import os
import urllib.request,json,time,pathlib,sys,datetime,subprocess
out=pathlib.Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
minutes=float(sys.argv[2]) if len(sys.argv)>2 else 5
def resources():
 result={}
 command="date -u --iso-8601=seconds; cat /proc/vmstat; cat /proc/meminfo"
 for n,node in enumerate(os.environ['VAL_NODES'].split(),1):
  result[f"node-{n:02d}"]=subprocess.check_output(["ssh","-o","BatchMode=yes",node,command],text=True)
 return result
(out/'resources-before.json').write_text(json.dumps(resources(),indent=2))
started_utc=datetime.datetime.now(datetime.timezone.utc).isoformat()
start=time.monotonic();rows=[]
while time.monotonic()-start<minutes*60:
 prompts=['Explain a reliable testing process for a distributed inference service. ', '日本語で分散推論の通信とメモリについて説明してください。 ', 'Describe how to test a Python sorting function. ', 'Summarize the benefits and limitations of model quantization. ']
 prompt=prompts[len(rows)%len(prompts)]+('Measure latency, verify numerical accuracy, and record resource use. '*45)+f' Trial {len(rows)}.'
 body=dict(model=os.environ['VAL_MODEL'],prompt=prompt,n_predict=128,temperature=0,seed=360035,cache_prompt=False,ignore_eos=True,stream=True,return_tokens=True)
 req=urllib.request.Request(os.environ.get('VAL_URL','http://127.0.0.1:8080')+'/completion',json.dumps(body).encode(),{'Content-Type':'application/json'})
 t=time.monotonic()
 arrivals=[]; chunk_token_counts=[]; data={}
 with urllib.request.urlopen(req,timeout=max(1,min(180,minutes*60+30-(time.monotonic()-start)))) as response:
  for line in response:
   if not line.startswith(b'data: '):continue
   event=json.loads(line[6:]);now=time.monotonic()
   if now-start>minutes*60+30: raise TimeoutError('Endurance deadline exceeded')
   if event.get('stop'):data=event
   else:
    count=len(event.get('tokens',[]))
    if count:
     arrivals.extend([now]*count);chunk_token_counts.append(count)
 gaps=[(b-a)*1000 for a,b in zip(arrivals,arrivals[1:])]
 assert data['tokens_predicted']==128,data
 rows.append(dict(utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),iteration=len(rows),arrival_count=len(arrivals),chunk_token_counts=chunk_token_counts,inter_token_ms=gaps,elapsed_s=time.monotonic()-t,ttft_ms=(arrivals[0]-t)*1000 if arrivals else None,timings=data['timings'],tokens_evaluated=data['tokens_evaluated']))
 (out/'endurance.json').write_text(json.dumps(dict(started_utc=started_utc,duration_s=time.monotonic()-start,records=rows),indent=2))
 print(json.dumps(rows[-1]),flush=True)

(out/'resources-after.json').write_text(json.dumps(resources(),indent=2))
