'use strict';'require ui';'require view';'require poll';'require dom';'require fs';

var UQMI = '/sbin/uqmi', WDM = '/dev/cdc-wdm0';
var CALLS = [
	['--get-serving-system', 'reg'],
	['--get-signal-info', 'sig'],
	['--get-current-settings', 'cfg'],
	['--uim-get-sim-state', 'sim'],
	['--get-iccid', 'iccid'],
	['--get-imsi', 'imsi'],
	['--get-imei', 'imei'],
	['--get-data-status', 'data']
];

function qmi(opt) {
	return fs.exec_direct(UQMI, ['-d', WDM, opt]).then(function(s) {
		try { return JSON.parse(s); }
		catch (e) { return s ? String(s).replace(/^"|"$/g, '') : null; }
	}).catch(function() { return null; });
}

function row(k, v) {
	return E('tr', {'class': 'tr'}, [
		E('td', {'class': 'td', 'width': '33%'}, E('strong', {}, [k])),
		E('td', {'class': 'td'}, [v == null || v === '' ? '--' : String(v)])
	]);
}

function section(title, rows) {
	var valid = rows.filter(function(r) { return r[1] != null && r[1] !== ''; });
	if (!valid.length)
		valid = [['状态', '--']];
	return E('div', {'class': 'cbi-section'}, [
		E('h2', {}, [title]),
		E('table', {'class': 'table'}, valid.map(function(r) { return row(r[0], r[1]); }))
	]);
}

return view.extend({
	load: function() {
		return Promise.all(CALLS.map(function(c) { return qmi(c[0]); })).then(function(vals) {
			var d = {};
			CALLS.forEach(function(c, i) { d[c[1]] = vals[i]; });
			return d;
		});
	},
	pollData: function(container) {
		poll.add(L.bind(function() {
			return this.load().then(L.bind(function(d) {
				dom.content(container, this.renderContent(d));
			}, this));
		}, this));
	},
	renderContent: function(d) {
		var reg = d.reg || {}, sig = d.sig || {}, cfg = d.cfg || {}, sim = d.sim || {};
		var ipv4 = cfg.ipv4 || {};
		return E('div', {}, [
			section('调制解调器', [
				['型号', 'CLM920-NC5 (Qualcomm 05c6:9025)'],
				['IMEI', typeof d.imei === 'string' ? d.imei : null],
				['数据状态', typeof d.data === 'string' ? d.data : null],
				['控制端口', WDM],
				['数据接口', 'wwan0']
			]),
			section('网络注册', [
				['运营商', reg.plmn_description],
				['PLMN', reg.plmn_mcc != null ? (reg.plmn_mcc + '/' + reg.plmn_mnc) : null],
				['注册状态', reg.registration],
				['接入技术', (reg.radio_interface || []).join(', ') || null],
				['漫游', reg.roaming],
				['RSSI', sig.rssi != null ? (sig.rssi + ' dBm') : null],
				['RSRP', sig.rsrp != null ? (sig.rsrp + ' dBm') : null],
				['RSRQ', sig.rsrq != null ? (sig.rsrq + ' dB') : null],
				['SNR', sig.snr != null ? (sig.snr + ' dB') : null]
			]),
			section('SIM 卡', [
				['卡状态', sim.card_application_state],
				['PIN 状态', sim.pin1_status],
				['ICCID', typeof d.iccid === 'string' ? d.iccid : null],
				['IMSI', typeof d.imsi === 'string' ? d.imsi : null]
			]),
			section('数据连接 (APN: cmnet)', [
				['IPv4 地址', ipv4.ip],
				['网关', ipv4.gateway],
				['子网掩码', ipv4.subnet],
				['DNS 1', ipv4.dns1],
				['DNS 2', ipv4.dns2],
				['MTU', cfg.mtu]
			])
		]);
	},
	render: function(d) {
		var content = E('div', {}, [E('h2', {}, ['蜂窝网络 (uqmi)']), E('div')]);
		var container = content.lastElementChild;
		dom.content(container, this.renderContent(d));
		this.pollData(container);
		return content;
	},
	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
