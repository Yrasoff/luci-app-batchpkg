"""Check the boundaries between read-only views, privileged actions and files."""
from pathlib import Path
import json

acl = json.loads(Path('root/usr/share/rpcd/acl.d/luci-app-batchpkg.json').read_text())['luci-app-batchpkg']
assert acl['read']['cgi-io'] == ['exec']
assert set(acl['read']) == {'cgi-io','file'}
assert set(acl['write']) == {'file','ubus'}
assert acl['write']['ubus'] == {'file':['write']}
for role, allowed in {
    'read': 'installed updates catalog info history progress versions health stats storage localmeta repometa policy monitoring protection',
    'write': 'refresh preview apply hold unhold snapshot download settings check selfupdate destination suggest archive manifest verify manage retention schedule monitor autoscan botstore botclear bottest confirm guardtest'
}.items():
    commands = acl[role]['file'].copy()
    if role == 'write':
        assert commands.pop('/tmp/luci-batchpkg/telegram.input') == ['write']
    for command, permissions in commands.items():
        path, action, *args = command.split()
        assert path == '/usr/libexec/batchpkg' and permissions == ['exec']
        assert action in allowed.split()
        assert args == (['now'] if action == 'monitor' else ['*'] if action in
            'localmeta repometa preview apply hold unhold settings selfupdate destination suggest archive manifest verify manage retention schedule autoscan confirm'.split() else [])
    assert len(commands) == len(allowed.split())
view = Path('htdocs/luci-static/resources/view/batchpkg.js').read_text()
assert 'innerHTML' not in view and 'eval(' not in view
print('ACL and UI boundaries OK')
