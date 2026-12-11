#!/usr/bin/env python3
import os
# Japanese chat-style decode benchmark through /v1/chat/completions (thinking off).
# usage: jp_bench.py <label>
import json, pathlib, statistics, sys, urllib.request

label = sys.argv[1]
set_name = sys.argv[2] if len(sys.argv) > 2 else 'a'
out = pathlib.Path(os.environ['VAL_OUT']) / ('jp-' + label + ('' if set_name == 'a' else '-' + set_name))
out.mkdir(parents=True, exist_ok=True)
prompts = [
    'DHCPの仕組みを初心者向けに3段落で説明してください。',
    'PythonでCSVファイルを読み込み、列ごとの平均値を計算するコードを書いて、使い方も説明してください。',
    '社内向けに、来週のサーバーメンテナンスのお知らせメールを丁寧な文体で作成してください。',
    '量子化したLLMを複数のJetsonで分散推論する利点と課題を整理してください。',
    '次の文章を自然な英語に翻訳してください：「本日の会議では、新しい評価手順と今後のスケジュールについて話し合いました。」',
]
if set_name == 'b':  # held-out prompts, not used to build the draft vocabulary
    prompts = [
        '梅雨の時期に洗濯物を早く乾かすコツを教えてください。',
        '新入社員向けに、報告・連絡・相談の大切さを説明する短い文章を書いてください。',
        'SQLでテーブルから重複行を削除する方法を例を交えて解説してください。',
        '京都で一日観光する場合のおすすめのモデルコースを提案してください。',
        '機械学習の過学習とは何か、防ぐ方法と合わせて説明してください。',
        '取引先へ納期遅延をお詫びするメールの文面を作成してください。',
    ]
rows = []
for i, p in enumerate(prompts):
    body = dict(model=os.environ['VAL_MODEL'], messages=[dict(role='user', content=p)], temperature=0, seed=360035,
                max_tokens=192, cache_prompt=False, chat_template_kwargs={'enable_thinking': False})
    req = urllib.request.Request(os.environ.get('VAL_URL','http://127.0.0.1:8080')+'/v1/chat/completions', json.dumps(body).encode(),
                                 {'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=300) as f:
        d = json.load(f)
    t = d['timings']
    rows.append(dict(prompt=i, predicted_n=t['predicted_n'], tps=t['predicted_per_second'],
                     text=d['choices'][0]['message']['content']))
    print(i, t['predicted_n'], round(t['predicted_per_second'], 2), flush=True)
(out / 'summary.json').write_text(json.dumps(rows, indent=2, ensure_ascii=False))
v = [r['tps'] for r in rows]
print('jp mean %.2f median %.2f' % (statistics.mean(v), statistics.median(v)))
