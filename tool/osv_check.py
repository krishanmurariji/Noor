"""Looks up every package in pubspec.lock in the OSV vulnerability database
(osv.dev). Exits 1 when any version Noor uses has a known vulnerability."""
import json
import re
import sys
import urllib.request

lock = open(sys.argv[1] if len(sys.argv) > 1 else 'pubspec.lock').read()
pkgs = re.findall(r'\n  (\S+):\n(?:    .*\n)*?    version: "([^"]+)"', lock)
queries = [{'package': {'name': n, 'ecosystem': 'Pub'}, 'version': v}
           for n, v in pkgs]
req = urllib.request.Request(
    'https://api.osv.dev/v1/querybatch',
    data=json.dumps({'queries': queries}).encode(),
    headers={'Content-Type': 'application/json'})
results = json.load(urllib.request.urlopen(req, timeout=60))['results']
found = [(pkgs[i], [v['id'] for v in r.get('vulns', [])])
         for i, r in enumerate(results) if r.get('vulns')]
print(f'checked {len(pkgs)} packages')
for (name, version), ids in found:
    print(f'VULNERABLE {name} {version}: {", ".join(ids)}')
sys.exit(1 if found else 0)
