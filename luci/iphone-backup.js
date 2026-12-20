'use strict';
'require view';
'require fs';
'require ui';
'require poll';

// LuCI page for ibackup: everything shown comes from `ibackup status`, every button runs one ibackup command.
const BIN = '/opt/iphone-backup/ibackup';
// The backup password is handed over in this file (RAM, readable by root only); ibackup removes it when read.
const PASSWORD_FILE = '/tmp/iphone-backup/password';
const KIND = { 'backup': '备份', 'encrypt-on': '开启备份加密', 'encrypt-off': '关闭备份加密' };
const RESULT = { success: [ '成功', '#16a34a' ], failed: [ '失败', '#dc2626' ], cancelled: [ '已取消', '#6b7280' ], stalled: [ '已停止', '#d97706' ] };

function pad(n) { return (n < 10 ? '0' : '') + n; }
function fmtTime(ts) {
	if (!ts) return '—';
	const d = new Date(ts * 1000);
	return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
}
function fmtAgo(ts) {
	if (!ts) return '从未';
	const s = Math.max(0, Date.now() / 1000 - ts);
	return s < 3600 ? Math.max(1, Math.round(s / 60)) + ' 分钟前' : s < 86400 ? Math.round(s / 3600) + ' 小时前' : Math.round(s / 86400) + ' 天前';
}
function fmtSize(kb) {
	if (kb == null) return '—';
	return kb >= 1048576 ? (kb / 1048576).toFixed(1) + ' GB' : kb >= 1024 ? (kb / 1024).toFixed(0) + ' MB' : kb + ' KB';
}
function fmtDuration(s) {
	if (s == null) return '—';
	return s >= 3600 ? Math.floor(s / 3600) + ' 小时 ' + Math.floor(s % 3600 / 60) + ' 分' : s >= 60 ? Math.floor(s / 60) + ' 分 ' + (s % 60) + ' 秒' : s + ' 秒';
}
function parse(res) {
	try { const v = JSON.parse(res.stdout || ''); if (v && typeof v === 'object') return v; } catch (e) { /* not JSON */ }
	return { ok: false, error: ((res.stderr || res.stdout || '') + '').trim() || '没有返回结果（退出码 ' + res.code + '）' };
}
function badge(text, color) {
	return E('span', { 'style': 'display:inline-block;padding:1px 8px;border-radius:10px;font-size:12px;color:#fff;background:' + color }, text);
}
function cell(title, content) { return E('td', { 'class': 'td', 'data-title': title }, content); }
function button(label, kind, handler) {
	return E('button', { 'class': 'btn cbi-button' + (kind ? ' cbi-button-' + kind : ''), 'style': 'margin:2px', 'click': handler }, label);
}

return view.extend({
	// one message at a time: a new one replaces the previous one
	note: function(text, kind) {
		if (this.lastNote && this.lastNote.parentNode) this.lastNote.parentNode.removeChild(this.lastNote);
		this.lastNote = ui.addNotification(null, E('p', {}, text), kind);
	},

	load: function() {
		return L.resolveDefault(fs.exec(BIN, [ 'status' ]), { code: 127, stdout: '', stderr: '找不到 ' + BIN + '：请重新运行安装脚本' });
	},

	// run one ibackup command, say what happened, refresh
	run: function(args, quiet) {
		const self = this;
		return fs.exec(BIN, args).then(function(res) {
			const r = parse(res);
			if (!r.ok) self.note(r.error || '操作失败', 'error');
			else if (r.message && !quiet) self.note(r.message, 'info');
			return r;
		}).catch(function(err) {
			self.note('操作失败：' + (err.message || err), 'error');
			return { ok: false };
		}).then(function(r) {
			return self.refresh().then(function() { return r; });
		});
	},

	confirm: function(title, text, label, danger, action) {
		ui.showModal(title, [
			E('p', {}, text),
			E('div', { 'class': 'right' }, [
				button('取消', null, ui.hideModal), ' ',
				button(label, danger ? 'negative' : 'action', function() { ui.hideModal(); action(); })
			])
		]);
	},

	encryptionDialog: function(device) {
		const self = this, on = !device.encrypt;
		const first = E('input', { 'type': 'password', 'class': 'cbi-input-password', 'style': 'width:100%', 'autocomplete': 'new-password' });
		const second = E('input', { 'type': 'password', 'class': 'cbi-input-password', 'style': 'width:100%', 'autocomplete': 'new-password' });
		const note = E('p', { 'style': 'color:#dc2626' });
		ui.showModal(on ? '开启备份加密' : '关闭备份加密', [
			E('p', {}, on
				? '加密后的备份包含健康数据、钥匙串（已保存的密码）和 Wi-Fi 密码，而且放在硬盘上的文件无法被直接读取。密码由 iPhone 保管，路由器不保存。'
				: '关闭加密需要输入当前的备份密码。之后的备份不再包含健康数据和钥匙串。'),
			on ? E('p', { 'style': 'font-weight:bold' }, '请务必记住这个密码：忘记后无法恢复这份备份，也只能在 iPhone 上“还原所有设置”才能重设。') : '',
			E('p', {}, [ on ? '备份密码' : '当前的备份密码', first ]),
			on ? E('p', {}, [ '再输入一次', second ]) : '',
			note,
			E('div', { 'class': 'right' }, [
				button('取消', null, ui.hideModal), ' ',
				button(on ? '开启加密' : '关闭加密', 'action', function() {
					if (!first.value) { note.textContent = '请输入密码'; return; }
					if (on && first.value !== second.value) { note.textContent = '两次输入的密码不一致'; return; }
					const password = first.value;
					first.value = second.value = '';
					ui.hideModal();
					fs.write(PASSWORD_FILE, password + '\n', 384).then(function() {
						return self.run([ 'encryption', device.udid, on ? 'on' : 'off' ]);
					}).catch(function(err) {
						self.note('无法提交密码：' + (err.message || err), 'error');
					});
				})
			])
		]);
	},

	renderSetup: function(s) {
		const notes = [], setup = s.setup || {}, store = s.storage || {};
		if (!setup.tools) notes.push([ 'error', '缺少工具：' + (setup.missing || []).join('、') + '。请安装 libimobiledevice-utils 和 usbmuxd。' ]);
		if (setup.tools && !setup.usbmuxd) notes.push([ 'error', 'usbmuxd 没有运行，数据线连接的设备无法被识别：/etc/init.d/usbmuxd start' ]);
		if (!store.ok) notes.push([ 'error', (store.error || '备份目录不可用') + '。请在下方“设置”里填写备份目录。' ]);
		if (store.warning) notes.push([ 'warning', store.warning ]);
		if (!setup.lockdown_persistent) notes.push([ 'warning', '配对记录保存在内存里，路由器重启后需要重新点“信任”。重新运行安装脚本可以把它放到闪存上。' ]);
		const facts = [
			'数据线备份：' + (setup.usbmuxd ? '可用' : '不可用'),
			'Wi-Fi 备份：' + (setup.netmuxd ? '可用（netmuxd 运行中）' : setup.netmuxd_installed ? 'netmuxd 已安装但没有运行' : '未安装 netmuxd，只能用数据线'),
			store.ok ? '备份磁盘剩余 ' + fmtSize(store.free_kb) + ' / 共 ' + fmtSize(store.total_kb) : null
		].filter(function(x) { return x; });
		return E('div', {}, [
			E('p', {}, facts.join(' · ')),
			E('div', {}, notes.map(function(n) { return E('div', { 'class': 'alert-message ' + n[0] }, n[1]); }))
		]);
	},

	renderJob: function(job) {
		const self = this;
		if (!job) return E('div');
		const percent = job.percent == null ? 0 : job.percent;
		const facts = [ '已用时 ' + fmtDuration(job.elapsed) ];
		if (job.kind === 'backup') {
			if (job.written_kb != null) facts.push('本次已写入 ' + fmtSize(job.written_kb));
			if (job.speed_kbps) facts.push('速度 ' + (job.speed_kbps / 1024).toFixed(1) + ' MB/s');
			if (job.eta_seconds != null) facts.push('预计还需 ' + fmtDuration(job.eta_seconds));
		}
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '正在' + (KIND[job.kind] || job.kind) + '：' + (job.name || job.udid) + (job.via === 'network' ? '（Wi-Fi）' : '（数据线）')),
			job.kind === 'backup' ? E('div', { 'class': 'cbi-progressbar', 'title': (job.percent == null ? '等待中' : percent + '%') }, E('div', { 'style': 'width:' + percent + '%' })) : '',
			E('p', {}, [ E('strong', {}, job.phase || ''), ' · ', facts.join(' · ') ]),
			job.hint ? E('div', { 'class': 'alert-message warning' }, job.hint) : '',
			E('pre', { 'style': 'max-height:180px;overflow:auto;white-space:pre-wrap;font-size:12px' }, job.log || ''),
			button('取消', 'negative', function() {
				self.confirm('取消任务', '停止正在进行的任务？已经传完的文件会保留，下次备份从这里继续。', '停止', true, function() { self.run([ 'cancel' ]); });
			})
		]);
	},

	renderDevices: function(s) {
		const self = this, busy = !!s.job, rows = (s.devices || []).map(function(d) {
			const ready = d.state === 'ready', actions = [];
			if (ready) {
				actions.push(button('立即备份', 'action', function() { self.run([ 'backup', d.udid ]); }));
				actions.push(button('完整备份', null, function() {
					self.confirm('完整备份', '重新从设备传输全部文件，而不是只传有变化的部分。耗时与第一次备份相当。', '开始', false, function() { self.run([ 'backup', d.udid, '--full' ]); });
				}));
				if (d.encrypt != null)
					actions.push(button(d.encrypt ? '关闭加密' : '开启加密', null, function() { self.encryptionDialog(d); }));
				actions.push(button('取消配对', null, function() {
					self.confirm('取消配对', '路由器将忘记与“' + (d.name || d.udid) + '”的配对，已有的备份不受影响。再次备份前需要重新点“信任”。', '取消配对', true, function() { self.run([ 'unpair', d.udid ]); });
				}));
			}
			else if (d.via === 'usb')
				actions.push(button('配对', 'action', function() { self.run([ 'pair', d.udid ]); }));
			actions.forEach(function(b) { if (busy) b.disabled = true; });
			return E('tr', { 'class': 'tr' }, [
				cell('设备', [ E('strong', {}, d.name || '未知设备'), E('br'), E('small', {}, [ d.model || '', d.ios ? ' · iOS ' + d.ios : '', d.serial ? ' · 序列号 ' + d.serial : '' ].join('')) ]),
				cell('连接', d.via === 'network' ? 'Wi-Fi' : '数据线'),
				cell('电量', d.battery == null ? '—' : d.battery + '%' + (d.charging ? ' ⚡' : '')),
				cell('已用空间', d.used_kb == null ? '—' : fmtSize(d.used_kb) + ' / ' + fmtSize(d.capacity_kb)),
				cell('备份加密', d.encrypt == null ? '—' : d.encrypt ? badge('已开启', '#16a34a') : badge('未开启', '#d97706')),
				cell('上次成功备份', ready ? fmtAgo(d.last_success) : '—'),
				cell('状态', ready ? badge('可以备份', '#16a34a') : [ badge('需要操作', '#d97706'), E('br'), E('small', {}, d.hint || '') ]),
				cell('操作', actions)
			]);
		});
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '已连接的设备'),
			rows.length ? E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [ '设备', '连接', '电量', '已用空间', '备份加密', '上次成功备份', '状态', '操作' ].map(function(t) { return E('th', { 'class': 'th' }, t); }))
			].concat(rows)) : E('p', { 'class': 'cbi-section-descr' },
				'没有检测到设备。第一次使用：用数据线把 iPhone 或 iPad 接到路由器的 USB 口，解锁屏幕，在弹出的“要信任此电脑吗？”里点“信任”。' +
				((s.setup || {}).netmuxd ? '配对过的设备和路由器在同一个 Wi-Fi 下时也会出现在这里。' : ''))
		]);
	},

	renderBackups: function(s) {
		const self = this, rows = (s.backups || []).map(function(b) {
			const state = b.complete === true ? badge('完整', '#16a34a') : b.complete === false ? badge('未完成', '#dc2626') : badge('未知', '#6b7280');
			const remove = button('删除', 'negative', function() {
				self.confirm('删除备份', '删除“' + (b.name || b.udid) + '”的备份（' + fmtSize(b.size_kb) + '）？删除后无法恢复。', '删除', true, function() { self.run([ 'delete', b.udid, '--yes' ]); });
			});
			remove.disabled = !!s.job;
			return E('tr', { 'class': 'tr' }, [
				cell('设备', [ E('strong', {}, b.name || '未知设备'), E('br'), E('small', {}, [ b.model || '', b.ios ? ' · iOS ' + b.ios : '', b.serial ? ' · 序列号 ' + b.serial : '' ].join('')) ]),
				cell('上次备份', [ fmtTime(b.last), E('br'), E('small', {}, fmtAgo(b.last)) ]),
				cell('大小', b.size_kb == null
					? button('统计大小', null, function() { self.run([ 'size', b.udid ]); })
					: [ fmtSize(b.size_kb), E('br'), E('small', {}, '统计于 ' + fmtAgo(b.sized_at)) ]),
				cell('加密', b.encrypted == null ? '—' : b.encrypted ? '是' : '否'),
				cell('状态', [ state, b.complete === false ? E('small', {}, [ E('br'), '上次没有传完，再备份一次即可接着传' ]) : '' ]),
				cell('位置', E('small', { 'style': 'word-break:break-all' }, b.path)),
				cell('操作', remove)
			]);
		});
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '已有的备份'),
			rows.length ? E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [ '设备', '上次备份', '大小', '加密', '状态', '位置', '操作' ].map(function(t) { return E('th', { 'class': 'th' }, t); }))
			].concat(rows)) : E('p', { 'class': 'cbi-section-descr' }, '还没有备份。每台设备保留一份备份，之后的备份只传输有变化的文件。')
		]);
	},

	renderHistory: function(s) {
		const rows = (s.history || []).map(function(h) {
			const r = RESULT[h.result] || [ h.result, '#6b7280' ];
			return E('tr', { 'class': 'tr' }, [
				cell('时间', fmtTime(h.time)),
				cell('设备', (h.name || h.udid) + (h.via === 'network' ? '（Wi-Fi）' : '')),
				cell('任务', (KIND[h.kind] || h.kind) + (h.full ? '（完整）' : '')),
				cell('结果', [ badge(r[0], r[1]), h.error ? E('small', {}, [ E('br'), h.error ]) : '' ]),
				cell('用时', fmtDuration(h.seconds)),
				cell('本次写入', h.written_kb == null ? '—' : fmtSize(h.written_kb))
			]);
		});
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '最近的记录'),
			rows.length ? E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [ '时间', '设备', '任务', '结果', '用时', '本次写入' ].map(function(t) { return E('th', { 'class': 'th' }, t); }))
			].concat(rows)) : E('p', { 'class': 'cbi-section-descr' }, '还没有记录。')
		]);
	},

	renderSettings: function(s) {
		const self = this, c = s.config || {};
		const field = function(id, value, attrs) { return E('input', Object.assign({ 'id': id, 'class': 'cbi-input-text', 'value': value == null ? '' : value }, attrs || {})); };
		const row = function(label, input, help) {
			return E('div', { 'class': 'cbi-value' }, [
				E('label', { 'class': 'cbi-value-title' }, label),
				E('div', { 'class': 'cbi-value-field' }, [].concat(input, help ? E('div', { 'class': 'cbi-value-description' }, help) : []))
			]);
		};
		const auto = E('input', { 'id': 'ib-auto', 'type': 'checkbox' });
		auto.checked = !!c.auto;
		const start = E('input', { 'id': 'ib-notify', 'type': 'checkbox' });
		start.checked = c.notify_start !== false;
		const clearBark = E('input', { 'type': 'checkbox' });
		const bark = field('ib-bark', '', { 'type': 'password', 'autocomplete': 'new-password', 'style': 'width:26em;max-width:100%',
			'placeholder': c.bark_configured ? '已配置，留空保留原地址' : 'https://api.day.app/你的Key' });
		return E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, '设置'),
			row('备份目录', field('ib-dir', c.dir, { 'style': 'width:26em;max-width:100%', 'placeholder': '/mnt/硬盘/iphone-backup' }), '放在挂载的硬盘上。一台 iPhone 的备份通常有几十到上百 GB。'),
			row('每天自动备份', [ auto, ' 在 ', field('ib-hour', c.hour, { 'type': 'number', 'min': 0, 'max': 23, 'style': 'width:5em' }), ' 点 ',
				field('ib-minute', c.minute, { 'type': 'number', 'min': 0, 'max': 59, 'style': 'width:5em' }), ' 分' ],
				'到点时备份所有已配对、连着数据线或在同一 Wi-Fi 下的设备。iOS 可能要求在设备上输入锁屏密码后备份才开始；没人确认时，这次备份会超时放弃。'),
			row('两次备份至少间隔', [ field('ib-interval', c.min_interval_hours, { 'type': 'number', 'min': 1, 'max': 720, 'style': 'width:6em' }), ' 小时' ], '自动备份跳过在这段时间内已经成功备份过的设备。'),
			row('没有进展时放弃', [ field('ib-stall', c.stall_minutes, { 'type': 'number', 'min': 5, 'max': 240, 'style': 'width:6em' }), ' 分钟' ], '设备离开或一直没有在设备上确认时，等这么久后停止任务。'),
				row('Bark 通知地址', c.bark_configured ? [ bark, ' ', clearBark, ' 清除已保存的地址' ] : bark, '备份完成或失败时推送到手机。已有地址不会在页面上回显。'),
			row('备份开始时也通知', start, '提醒你到设备上输入锁屏密码。'),
			E('div', { 'class': 'cbi-page-actions' }, button('保存设置', 'apply', function() {
				const get = function(id) { return document.getElementById(id); };
				const args = [ 'set', 'auto=' + get('ib-auto').checked, 'notify_start=' + get('ib-notify').checked, 'hour=' + get('ib-hour').value, 'minute=' + get('ib-minute').value,
						'min_interval_hours=' + get('ib-interval').value, 'stall_minutes=' + get('ib-stall').value ];
					if (clearBark.checked && bark.value.trim()) {
						self.note('请先取消勾选清除地址，或留空新地址。', 'error');
						return;
					}
					if (clearBark.checked || bark.value.trim()) args.push('bark_url=' + bark.value.trim());
				if (get('ib-dir').value.trim()) args.push('dir=' + get('ib-dir').value.trim());
				self.run(args, true).then(function(r) {
					if (r && r.ok) {
						self.note('设置已保存。', 'info');
						self.settingsShown = false;
						return self.refresh();
					}
				});
			}))
		]);
	},

	paint: function(s) {
		const live = document.getElementById('ib-live'), settings = document.getElementById('ib-settings');
		if (!live) return;
		if (!s.ok) {
			L.dom.content(live, E('div', { 'class': 'alert-message error' }, s.error || '无法读取状态'));
			return;
		}
		L.dom.content(live, [ this.renderSetup(s), this.renderJob(s.job), this.renderDevices(s), this.renderBackups(s), this.renderHistory(s) ]);
		// the form is drawn once, so a refresh never wipes what is being typed
		if (!this.settingsShown) {
			L.dom.content(settings, this.renderSettings(s));
			this.settingsShown = true;
		}
		const version = document.getElementById('ib-version');
		if (version) version.textContent = 'ibackup ' + (s.version || '');
	},

	refresh: function() {
		const self = this, seq = this.refreshSeq = (this.refreshSeq || 0) + 1;
		return L.resolveDefault(fs.exec(BIN, [ 'status' ]), null).then(function(res) {
			if (seq === self.refreshSeq) self.paint(res ? parse(res) : { ok: false, error: '无法读取状态，请检查连接' });
		});
	},

	render: function(res) {
		const self = this, s = parse(res);
		const page = E('div', {}, [
			E('h2', {}, 'iPhone 备份'),
			E('div', { 'class': 'cbi-map-descr' }, [ '把 iPhone 和 iPad 的整机备份保存到这台路由器的硬盘上（与电脑上“访达 / iTunes”的本地备份格式相同）。',
				E('span', { 'id': 'ib-version', 'style': 'float:right;color:#9ca3af' }, '') ]),
			E('div', { 'id': 'ib-live' }),
			E('div', { 'id': 'ib-settings' })
		]);
		window.setTimeout(function() { self.paint(s); }, 0);
		poll.add(function() { return self.refresh(); }, 5);
		return page;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
