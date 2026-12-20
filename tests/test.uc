// Tests for ibackup: the real command line against stand-ins for the libimobiledevice tools (tests/fake).
// Run on OpenWrt (or in an OpenWrt rootfs container):  ucode tests/test.uc
import * as fs from 'fs';

const ROOT = fs.realpath(fs.dirname(sourcepath()) + '/..');
const TMP = '/tmp/ibackup-test-' + time() + '-' + fs.readlink('/proc/self');   // fs.mkdtemp is missing in older ucode
fs.mkdir(TMP, 0700);
const W = TMP + '/world', HOME = TMP + '/home', RUN = TMP + '/run', DIR = TMP + '/backups';
const A = '00008130-001A2B3C4D5E6F70', B = '00008110-000A1B2C3D4E5F60', OLD = '0123456789abcdef0123456789abcdef01234567';
let failed = 0, passed = 0;

function check(ok, text, detail) {
	if (ok) passed++; else failed++;
	print(ok ? '  ok   ' : '  FAIL ', text, '\n');
	if (!ok && detail != null)
		print('       ', sprintf('%J', detail), '\n');
}
function shq(s) { return "'" + replace('' + s, /'/g, "'\\''") + "'"; }
function start(args, env) {
	let prefix = sprintf('PATH=%s IBACKUP_HOME=%s IBACKUP_RUN=%s IBACKUP_FAKE=%s IBACKUP_LOCKDOWN=%s IBACKUP_SELF=%s ',
		shq(ROOT + '/tests/fake:' + getenv('PATH')), shq(HOME), shq(RUN), shq(W), shq(TMP + '/lockdown'), shq(ROOT + '/ibackup'));
	for (let k in env)
		prefix += k + '=' + shq(env[k]) + ' ';
	return fs.popen(prefix + shq(ROOT + '/ibackup') + ' ' + join(' ', map(args, shq)) + ' 2>&1', 'r');
}
function finish(p) {
	let text = p.read('all'), code = p.close(), value = null;
	try { value = json(text); } catch (e) { }
	return { code: code, text: text, json: value ?? {} };
}
function cli(args, env) { return finish(start(args, env)); }
function device(udid, fields) {
	let text = '';
	for (let k in fields)
		text += k + '=' + shq(fields[k]) + '\n';
	fs.writefile(W + '/' + udid + '.env', text);
}
function world(name, list) { fs.writefile(W + '/' + name, join('\n', list) + (length(list) ? '\n' : '')); }
function status(extra) { return cli([ 'status', ...(extra ?? []) ]).json; }
function wait_idle(seconds) {
	for (let i = 0; i < seconds * 5; i++) {
		if (!status().job)
			return true;
		sleep(200);
	}
	return false;
}
function file(name) { return fs.readfile(name) ?? ''; }

for (let d in [ W, HOME, RUN, TMP + '/lockdown' ])
	fs.mkdir(d);
fs.writefile(W + '/usbmuxd', '');

print('Setup and settings:\n');
let s = status();
check(s.ok && s.setup.tools && s.setup.usbmuxd && !s.setup.netmuxd && !s.setup.lockdown_persistent, 'tools found, usbmuxd running, no netmuxd, pairing store not persistent');
check(!s.storage.ok && length(s.devices) == 0 && length(s.backups) == 0 && s.job == null, 'no backup directory yet: nothing listed');
check(cli([ 'set', 'dir=relative/path' ]).code == 1 && cli([ 'set', 'dir=/tmp/../etc' ]).code == 1 && cli([ 'set', 'hour=24' ]).code == 1 &&
      cli([ 'set', 'auto=yes' ]).code == 1 && cli([ 'set', 'nonsense=1' ]).code == 1 && cli([ 'set', 'bark_url=ftp://x' ]).code == 1, 'bad settings are refused');
let other = '0 6 * * * /usr/bin/other-job\n# iphone-backup-notes\n';
fs.writefile(W + '/crontab', other);
let r = cli([ 'set', 'dir=' + DIR + '/', 'auto=true', 'hour=2', 'minute=15', 'bark_url=https://bark.example/KEY123456' ]);
check(r.json.ok && r.json.config.dir == DIR && fs.stat(DIR)?.type == 'directory', 'backup directory is created and stored without the trailing slash');
check(file(W + '/crontab') == other + '15 2 * * * ' + ROOT + '/ibackup auto >/dev/null 2>&1 # iphone-backup\n', 'schedule added to the crontab, other lines kept');
cli([ 'set', 'hour=4' ]);
check(length(match(file(W + '/crontab'), /# iphone-backup\n/g)) == 1 && index(file(W + '/crontab'), '15 4 * * *') > 0, 'changing the time replaces the line');
cli([ 'set', 'auto=false' ]);
check(file(W + '/crontab') == other, 'switching the schedule off removes only our line');
for (let failure in [ 'cron-read-error', 'cron-write-error' ]) {
	let original = file(HOME + '/config.json');
	fs.writefile(W + '/' + failure, '');
	r = cli([ 'set', 'auto=true' ]);
	fs.unlink(W + '/' + failure);
	check(r.code == 1 && file(W + '/crontab') == other && file(HOME + '/config.json') == original, failure + ': no schedule or setting is lost');
	fs.writefile(W + '/crontab', other);
	cli([ 'set', 'auto=false' ]);
}
fs.unlink(W + '/crontab');
check(cli([ 'set', 'auto=true' ]).json.ok && index(file(W + '/crontab'), '15 4 * * *') == 0, 'first cron entry on a new router');
cli([ 'set', 'auto=false' ]);
fs.chmod(DIR, 0750);
cli([ 'set', 'dir=' + DIR ]);
check(fs.stat(DIR).mode == 0750 && cli([ 'set', 'dir=' + TMP + '/invalid', 'hour=80' ]).code == 1 && fs.stat(TMP + '/invalid') == null, 'settings never chmod an existing disk or create a directory on invalid input');
s = status();
check(s.storage.ok && s.storage.free_kb > 0 && s.storage.mount == '/mnt/test disk', 'storage reports free space and a mount containing spaces');
check(s.config.bark_configured && index(sprintf('%J', s), 'KEY123456') < 0, 'read-only status never discloses the notification URL');
fs.symlink(TMP + '/persist', TMP + '/lockdown2');
check(cli([ 'status' ], { IBACKUP_LOCKDOWN: TMP + '/lockdown2' }).json.setup.lockdown_persistent == false, 'a pairing store that links into /tmp is not persistent');

print('Devices and pairing:\n');
device(A, { NAME: 'Tom & Jerry’s iPhone', PRODUCT: 'iPhone16,1', IOS: '18.1.1', SERIAL: 'F2LXK0FAKE01', STATE: 'trust', ENCRYPT: 'false', BATTERY: '77', CAPACITY: '128000000000', AVAILABLE: '28000000000' });
world('usb', [ A, 'not-a-udid' ]);
world('paired', []);
s = status();
let d = s.devices[0];
check(length(s.devices) == 1 && d.udid == A && d.via == 'usb' && d.state == 'trust' && !d.paired && d.name == 'Tom & Jerry’s iPhone' && d.model == 'iPhone 15 Pro' && d.ios == '18.1.1' && d.serial == null,
      'an untrusted device shows its name and model and asks for the trust dialog');
r = cli([ 'pair', A ]);
check(r.code == 1 && r.json.state == 'trust' && index(r.json.error, '信任') > 0, 'pairing before the dialog is answered explains what to do');
check(cli([ 'backup', A ]).code == 1 && cli([ 'pair', 'x; rm -rf /' ]).code == 1 && cli([ 'backup', B ]).code == 1, 'no backup of an untrusted, invalid or absent device');
device(A, { NAME: 'Tom & Jerry’s iPhone', PRODUCT: 'iPhone16,1', IOS: '18.1.1', SERIAL: 'F2LXK0FAKE01', STATE: 'ready', ENCRYPT: 'false', BATTERY: '77', CAPACITY: '128000000000', AVAILABLE: '28000000000' });
r = cli([ 'pair', A ]);
check(r.json.ok && trim(file(W + '/paired')) == A, 'pairing succeeds once the device is trusted');
s = status();
d = s.devices[0];
check(d.state == 'ready' && d.paired && d.battery == 77 && d.charging && d.capacity_kb == 125000000 && d.used_kb == 97656250 && d.encrypt === false && d.serial == '••••KE01' && s.paired[0] == A && !d.has_backup,
      'a trusted device reports battery, storage, encryption and a masked serial number');
check(index(sprintf('%J', s), 'F2LXK0FAKE01') < 0, 'the full serial number is never in the status');

print('Backup:\n');
r = cli([ 'backup', A ]);
check(r.code == 1 && index(r.json.error, '空间可能不够') == 0 && fs.stat(DIR + '/' + A) == null, 'a first backup is refused when the device holds more than the disk has free');
check(index(r.json.error, '93.1 GB') > 0, 'the space a device uses is taken from the free space it shows, not from TotalDataAvailable', r.json);
// The client writes Info.plist before the device can refuse the first transfer.
fs.mkdir(DIR + '/' + A, 0700);
fs.writefile(DIR + '/' + A + '/Info.plist', '<plist><dict/></plist>');
r = cli([ 'backup', A ]);
check(r.code == 1 && index(r.json.error, '空间可能不够') == 0 && !fs.stat(W + '/calls'),
      'an Info.plist left by an interrupted first attempt cannot bypass the space check');
device(A, { NAME: 'Tom & Jerry’s iPhone', PRODUCT: 'iPhone16,1', IOS: '18.1.1', SERIAL: 'F2LXK0FAKE01', STATE: 'ready', ENCRYPT: 'false', BATTERY: '77', CAPACITY: '64000000000', AVAILABLE: '63900000000' });
r = cli([ 'backup', A ], { FAKE_STEPS: '8', FAKE_DELAY: '1' });
check(r.json.ok, 'backup starts in the background');
sleep(3500);
s = status();
check(s.job && s.job.kind == 'backup' && s.job.udid == A && s.job.percent > 0 && s.job.percent < 100 && s.job.phase == '接收文件' && s.job.via == 'usb' && index(s.job.log, '% Finished') > 0,
      'status shows the running job with its progress (' + s.job?.percent + '%)');
check(length(match(s.job.log, /% Finished/g)) == 1, 'redrawn progress bars are collapsed to the newest one');
check(cli([ 'backup', A ]).code == 1 && cli([ 'delete', A, '--yes' ]).code == 1, 'a second job and deleting the backup in progress are refused');
check(cli([ 'set', 'dir=' + TMP + '/new' ]).code == 1 && cli([ 'unpair', A ]).code == 1, 'a job also protects its backup path and device pairing');
check(wait_idle(20), 'the job ends');
s = status();
let b = s.backups[0], h = s.history[0];
check(length(s.backups) == 1 && b.udid == A && b.name == 'Tom & Jerry’s iPhone' && b.model == 'iPhone 15 Pro' && b.ios == '18.1.1' && b.complete === true && b.encrypted === false && b.size_kb >= 512 &&
      b.last == 1795836672 && b.last_success > 0 && b.connected && b.serial == '••••KE01', 'the backup is listed: name, model, version, finished, not encrypted, size, date', b);
check(h.result == 'success' && h.kind == 'backup' && h.size_kb >= 512 && h.seconds >= 7 && !h.full && h.error == null && s.devices[0].has_backup, 'history has the successful run');
check(length(match(file(W + '/curl.log'), /bark\.example\/KEY123456/g)) == 2 && index(file(W + '/curl.log'), '开始备份') > 0 && index(file(W + '/curl.log'), '备份完成') > 0, 'Bark was told at the start and at the end');
check(index(file(W + '/calls'), A + ' backup full=0 network=0') == 0 && length(fs.lsdir(DIR + '/.ibackup/logs')) == 1 && index(cli([ 'log' ]).text, 'Backup Successful.') > 0, 'incremental by default; the log is kept');
cli([ 'backup', A, '--full' ]);
wait_idle(20);
check(index(file(W + '/calls'), 'backup full=1') > 0 && status().history[0].full === true, '--full forces a full backup');

print('Failures:\n');
let success = status().backups[0].last_success;
for (let mode in [ 'late-failure', 'unfinished' ]) {
	fs.writefile(W + '/backup.mode', mode);
	cli([ 'backup', A ]);
	wait_idle(20);
	s = status();
	check(s.history[0].result == 'failed' && s.backups[0].last_success == success, mode + ': success text alone cannot confirm a usable backup');
}
fs.writefile(W + '/backup.mode', 'fail');
cli([ 'backup', A ]);
wait_idle(20);
s = status();
check(s.history[0].result == 'failed' && index(s.history[0].error, 'Could not receive') >= 0 && s.backups[0].complete === false && index(file(W + '/curl.log'), '备份失败') > 0,
      'a failed transfer is recorded with its reason, the backup is marked unfinished, Bark is told', [ s.history[0], s.backups[0] ]);
fs.writefile(W + '/backup.mode', 'passcode');
cli([ 'backup', A ]);
sleep(600);
s = status();
check(s.job && s.job.phase == '等待设备开始' && index(s.job.hint, '锁屏密码') > 0, 'while the device has not confirmed, the page says to enter the passcode');
wait_idle(20);
check(index(status().history[0].error, '锁屏密码') > 0, 'an unconfirmed backup fails with that explanation');
fs.writefile(W + '/backup.mode', 'nospace');
cli([ 'backup', A ]);
wait_idle(20);
check(index(status().history[0].error, '备份盘空间不够') > 0, 'a backup the device refuses for lack of space says so, even though the passcode prompt came first', status().history[0]);
fs.writefile(W + '/backup.mode', 'hang');
cli([ 'backup', A ], { IBACKUP_STALL_SECONDS: '3' });
check(wait_idle(30), 'a job without any progress is stopped');
s = status();
check(s.history[0].result == 'stalled' && index(s.history[0].error, '没有任何进展') > 0, 'and recorded as stalled');
fs.writefile(W + '/backup.mode', 'ok');
cli([ 'backup', A ], { FAKE_STEPS: '60', FAKE_DELAY: '1' });
sleep(1500);
r = cli([ 'cancel' ]);
check(r.json.ok && wait_idle(15), 'a running backup can be cancelled');
s = status();
check(s.history[0].result == 'cancelled' && s.history[0].written_kb != null && fs.stat(DIR + '/' + A + '/ab/file1') != null && cli([ 'cancel' ]).code == 1, 'recorded as cancelled; what was received stays');

print('Encryption, Wi-Fi, schedule:\n');
check(cli([ 'encryption', A, 'on' ]).code == 1 && cli([ 'encryption', A, 'maybe' ], { BACKUP_PASSWORD: 'x' }).code == 1, 'encryption needs a password and on|off');
r = cli([ 'encryption', A, 'on' ], { BACKUP_PASSWORD: 'correct horse' });
wait_idle(15);
s = status([ '--fresh' ]);
check(r.json.ok && s.history[0].kind == 'encrypt-on' && s.history[0].result == 'success' && s.devices[0].encrypt === true && index(file(W + '/calls'), 'encryption on network=0 pw=set') > 0 &&
      index(file(HOME + '/history.jsonl') + file(DIR + '/.ibackup/logs/' + fs.lsdir(DIR + '/.ibackup/logs')[0]), 'correct horse') < 0, 'encryption is switched on with the password from the environment; the password is stored nowhere', [ r.json, s.history[0], s.devices[0], file(W + '/calls') ]);
cli([ 'backup', A ]);
wait_idle(20);
check(status().backups[0].encrypted === true && status().backups[0].complete === true, 'the next backup is listed as encrypted');
// the LuCI page cannot set environment variables: it leaves the password in a file
fs.writefile(RUN + '/password', 'from the page\n');
r = cli([ 'encryption', A, 'off' ]);
wait_idle(15);
s = status([ '--fresh' ]);
check(r.json.ok && s.history[0].kind == 'encrypt-off' && s.history[0].result == 'success' && s.devices[0].encrypt === false && fs.stat(RUN + '/password') == null &&
      index(file(W + '/calls'), 'encryption off network=0 pw=set') > 0, 'a password left in the hand-over file is used once and the file is removed');
fs.writefile(RUN + '/password', 'x\n');
check(cli([ 'encryption', B, 'on' ]).code == 1 && fs.stat(RUN + '/password') == null, 'a refused request removes the hand-over file too');
fs.writefile(RUN + '/password', 'unused\n');
check(cli([ 'encryption', 'invalid', 'off' ]).code == 1 && fs.stat(RUN + '/password') == null, 'invalid requests do not leave a password for a later device');
cli([ 'encryption', A, 'on' ], { BACKUP_PASSWORD: 'correct horse' });
wait_idle(15);
device(B, { NAME: '小明的 iPad', PRODUCT: 'iPad99,9', IOS: '18.2', SERIAL: 'DMPXFAKE0002', STATE: 'ready', ENCRYPT: 'false', BATTERY: '41', CAPACITY: '64000000000', AVAILABLE: '60000000000' });
world('net', [ B, A ]);
world('paired', [ A, B ]);
fs.mkdir(DIR + '/' + B, 0700);
fs.writefile(DIR + '/' + B + '/Info.plist', '<plist><dict/></plist>');
check(length(status([ '--fresh' ]).devices) == 1, 'network devices are not looked for while netmuxd is not running');
fs.writefile(W + '/netmuxd', '');
s = status([ '--fresh' ]);
check(length(s.devices) == 2 && s.devices[0].udid == A && s.devices[0].via == 'usb' && s.devices[1].udid == B && s.devices[1].via == 'network' && s.devices[1].model == 'iPad99,9' && s.setup.netmuxd,
      'with netmuxd a device on Wi-Fi is listed; a device seen both ways is used by cable; unknown models keep their identifier');
let before = file(W + '/calls');
r = cli([ 'auto' ]);
check(length(r.json.ran) == 0 && file(W + '/calls') == before, 'a leftover cron entry cannot run a disabled schedule');
cli([ 'set', 'auto=true' ]);
for (let free in [ '2000000', '512000' ]) {
	r = cli([ 'auto' ], { FAKE_FREE_KB: free });
	check(r.json.skipped?.[0]?.udid == B && file(W + '/calls') == before, 'automatic backup respects available space (' + free + ' KiB)');
}
r = cli([ 'auto' ]);
s = status();
check(length(r.json.ran) == 1 && r.json.ran[0].udid == B && r.json.ran[0].via == 'network' && r.json.ran[0].result == 'success' && index(file(W + '/calls'), B + ' backup full=0 network=1') > 0 && length(s.backups) == 2,
      'the scheduled run backs up the device that is due (over Wi-Fi) and skips the one backed up recently');
check(length(cli([ 'auto' ]).json.ran) == 0, 'a second scheduled run has nothing to do');
check(cli([ 'backup', B ], { FAKE_FREE_KB: '2000000' }).json.ok && wait_idle(20),
      'after a complete backup, an incremental run does not need room for a second full copy');
check(cli([ 'backup', B, '--force' ], { FAKE_FREE_KB: '512000' }).code == 1, 'even --force respects the minimum free space');
world('usb', []);
check(cli([ 'backup', A ]).json.ok && wait_idle(20) && index(file(W + '/calls'), A + ' backup full=0 network=1') > 0, 'without the cable the same device is backed up over Wi-Fi', [ status().history[0], file(W + '/calls') ]);

print('Concurrent launch:\n');
let slow = { FAKE_STEPS: '3', FAKE_DELAY: '1' };
before = file(W + '/calls');
let p1 = start([ 'backup', A ], slow), p2 = start([ 'backup', B ], slow);
let one = finish(p1), two = finish(p2);
check(wait_idle(18) && !!one.json.ok != !!two.json.ok && length(match(substr(file(W + '/calls'), length(before)), / backup /g)) == 1,
      'two simultaneous starts yield a single accepted worker and one transfer');

print('Backups on disk:\n');
fs.mkdir(DIR + '/' + OLD);
fs.writefile(DIR + '/' + OLD + '/Info.plist', '<plist><dict>\n<key>Device Name</key>\n<string>Old &lt;iPhone&gt;</string>\n<key>Last Backup Date</key>\n<date>2024-02-29T23:59:59Z</date>\n<key>Product Type</key>\n<string>iPhone12,1</string>\n</dict></plist>');
fs.mkdir(DIR + '/not-a-backup');
fs.mkdir(DIR + '/00008999-0000000000000000');
s = status();
b = filter(s.backups, x => x.udid == OLD)[0];
check(length(s.backups) == 3 && b.name == 'Old <iPhone>' && b.model == 'iPhone 11' && b.last == 1709251199 && b.complete == null && b.size_kb == null && !b.connected,
      'a backup made by another tool is listed from its Info.plist; other directories are ignored');
check(cli([ 'size', OLD, '--now' ]).json.size_kb > 0 && filter(status().backups, x => x.udid == OLD)[0].size_kb > 0, 'its size can be measured');
check(cli([ 'delete', OLD ]).code == 1 && cli([ 'delete', '00008999-0000000000000000', '--yes' ]).code == 1 && cli([ 'delete', '../etc', '--yes' ]).code == 1 && fs.stat(DIR + '/00008999-0000000000000000') != null,
      'deleting needs --yes and only removes directories that are backups');
check(cli([ 'delete', OLD, '--yes' ]).json.ok && fs.stat(DIR + '/' + OLD) == null && length(status().backups) == 2, 'a backup can be deleted');
world('usb', [ A ]);
check(cli([ 'unpair', A ]).json.ok && index(file(W + '/paired'), A) < 0, 'a device can be unpaired');
check(length(fs.lsdir(RUN) ?? []) < 12 && fs.stat(RUN + '/job.json') == null, 'no job files are left behind');

system([ 'rm', '-rf', TMP ]);
print(sprintf('\n%d passed, %d failed\n', passed, failed));
exit(failed ? 1 : 0);
