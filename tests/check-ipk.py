"""Verify the published opkg layout without installing or extracting it."""
import io
import re
import sys
import tarfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
version = re.search(r"^const VERSION = '(\d+\.\d+\.\d+)';", (root / 'ibackup').read_text(), re.M)[1]
package = Path(sys.argv[1])
assert package.name == f'luci-app-iphone-backup_{version}_all.ipk'
payload = {
    './opt/iphone-backup/ibackup': 'ibackup',
    './etc/init.d/iphone-backup': 'files/iphone-backup.init',
    './lib/upgrade/keep.d/iphone-backup': 'files/iphone-backup.keep',
    './usr/share/luci/menu.d/luci-app-iphone-backup.json': 'luci/menu.json',
    './usr/share/rpcd/acl.d/luci-app-iphone-backup.json': 'luci/acl.json',
    './www/luci-static/resources/view/iphone-backup.js': 'luci/iphone-backup.js',
}

with tarfile.open(package) as ipk:
    assert set(ipk.getnames()) == {'./debian-binary', './control.tar.gz', './data.tar.gz'}
    assert ipk.extractfile('./debian-binary').read().strip() == b'2.0'
    with tarfile.open(fileobj=io.BytesIO(ipk.extractfile('./control.tar.gz').read())) as control:
        fields = dict(line.split(': ', 1) for line in control.extractfile('./control').read().decode().splitlines())
        assert fields['Package'] == 'luci-app-iphone-backup'
        assert fields['Version'] == version and fields['Architecture'] == 'all'
        required = {'libimobiledevice-utils', 'usbmuxd', 'ucode', 'ucode-mod-fs', 'ucode-mod-uloop',
                    'luci-base', 'rpcd-mod-file', 'curl', 'ca-bundle'}
        assert required <= set(fields['Depends'].split(', '))
        for hook in ('preinst', 'postinst', 'prerm'):
            assert control.getmember('./' + hook).mode == 0o755
            assert control.extractfile('./' + hook).read() == (root / 'packaging' / hook).read_bytes()
    with tarfile.open(fileobj=io.BytesIO(ipk.extractfile('./data.tar.gz').read())) as data:
        assert all(f.uid == f.gid == 0 for f in data)
        assert {f.name for f in data if not f.isdir()} == set(payload) | {'./usr/bin/ibackup'}
        link = data.getmember('./usr/bin/ibackup')
        assert link.issym() and link.linkname == '/opt/iphone-backup/ibackup'
        assert data.getmember('./opt/iphone-backup').mode == 0o700
        for dest, src in payload.items():
            assert data.extractfile(dest).read() == (root / src).read_bytes()
            if src in ('ibackup', 'files/iphone-backup.init'):
                assert data.getmember(dest).mode == 0o755
print(f'IPK {version}: dependencies, hooks, permissions and exact deployment payload verified')
