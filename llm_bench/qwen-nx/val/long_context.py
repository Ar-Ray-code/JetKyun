import os
import json, pathlib, time, urllib.request, subprocess
import sys
root=pathlib.Path(sys.argv[1])
root.mkdir(parents=True,exist_ok=True)
model=os.environ['VAL_MODEL']
def request(path,body):
 req=urllib.request.Request(os.environ.get('VAL_URL','http://127.0.0.1:8080')+'/'+path,json.dumps(body).encode(),{'Content-Type':'application/json'})
 with urllib.request.urlopen(req,timeout=300) as response:return json.load(response)
def resources():
 return {str(i):subprocess.check_output(['ssh','-o','BatchMode=yes',n,'cat /proc/meminfo /proc/vmstat'],text=True) for i,n in enumerate(os.environ['VAL_NODES'].split(),1)}
chunk=request('tokenize',{'model':model,'content':'Measure memory use and check numerical accuracy before accepting an optimization. ','add_special':False})['tokens']
suffix=request('tokenize',{'model':model,'content':'\nSummarize this testing principle in one sentence.','add_special':False})['tokens']
tokens=(chunk*((15360//len(chunk))+1))[:15360-len(suffix)]+suffix
assert len(tokens)==15360
(root/'long-resources-before.json').write_text(json.dumps(resources(),indent=2))
start=time.monotonic()
result=request('completion',dict(model=model,prompt=tokens,n_predict=32,temperature=0,seed=360035,cache_prompt=False,ignore_eos=True,return_tokens=True))
(root/'long-context.json').write_text(json.dumps(dict(input_tokens=len(tokens),elapsed_s=time.monotonic()-start,response=result),indent=2))
assert result['tokens_predicted']==32,result
assert result['tokens_evaluated']>=15360,result['tokens_evaluated']
assert not result.get('truncated',False),result
(root/'long-resources-after.json').write_text(json.dumps(resources(),indent=2))
print(json.dumps(dict(input_tokens=len(tokens),tokens_evaluated=result['tokens_evaluated'],timings=result['timings'])))
