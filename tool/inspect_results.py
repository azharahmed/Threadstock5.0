import json

data = json.load(open('test_reports/latest/results.json', encoding='utf-8'))
results = data.get('results', [])
fails = [r for r in results if not r.get('passed')]
print(f"Total results: {len(results)}, Failed: {len(fails)}")

grouped = {}
for r in fails:
    prefix = r.get('id', '').split('-')[0]
    grouped.setdefault(prefix, []).append(r)

for prefix, items in sorted(grouped.items()):
    print(f"\nPrefix {prefix}: {len(items)} failed")
    for item in items[:10]:
        print(f"  {item.get('id')}: {item.get('name')} | {item.get('message') or item.get('error') or item.get('details')}")
