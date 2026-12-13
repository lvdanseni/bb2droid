#!/bin/bash
python3 - << 'EOF'
import json
d = json.load(open('/home/builder/bb2droid/release-dev6/release.json'))
print('version:', d.get('version'), 'flavour:', d.get('flavour'))
for a in d.get('assets', []):
    print(repr(a.get('file')), a.get('size'), (a.get('sha256') or '')[:16])
EOF
ls -la /home/builder/bb2droid/release-dev6/ | head -12