'use strict';
'require view';
'require fs';
'require ui';
'require poll';
'require uci';

const BOARD_STATUS_SCRIPT = '/usr/local/bin/itemized-kindle-status.sh';
const BOARD_LOCATIONS_SCRIPT = '/usr/local/bin/itemized-kindle-locations.sh';
const BOARD_RENDER_SCRIPT = '/usr/local/bin/itemized-kindle-render.sh';
const BOARD_PAIR_START_SCRIPT = '/usr/local/bin/itemized-kindle-pair-start.sh';
const BOARD_PAIR_POLL_SCRIPT = '/usr/local/bin/itemized-kindle-pair-poll.sh';
const BOARD_ENABLE_SCRIPT = '/usr/local/bin/itemized-kindle-board-enable.sh';
const BOARD_DISABLE_SCRIPT = '/usr/local/bin/itemized-kindle-board-disable.sh';
const BOARD_PORT_SCRIPT = '/usr/local/bin/itemized-kindle-board-port.sh';
const BOARD_TOKEN_SCRIPT = '/usr/local/bin/itemized-kindle-board-token.sh';
const BOARD_TOKEN_TEMP = '/etc/itemized-kindle/token.new';
const BOARD_SERVICE = '/etc/init.d/itemized-kindle';
const BOARD_CONFIG = 'itemized_kindle';
const BOARD_SECTION = 'board';
const DEFAULT_API_URL = 'http://127.0.0.1:8080';

function parseKeyValues(text) {
	var values = {};

	String(text || '').split('\n').forEach(function(line) {
		var pos = line.indexOf('=');

		if (pos < 1)
			return;

		values[line.substring(0, pos)] = line.substring(pos + 1);
	});

	return values;
}

function emptyBoardStatus() {
	return {
		error: true,
		exists: false,
		updated: '',
		cronjob: false,
		crond: false,
		nginx: false,
		api: false,
		token: false,
		enabled: true,
		refreshInterval: 1,
		refreshService: false,
		webPort: '8081',
		webBackend: 'none',
		webDesired: '',
		webConflict: false,
		webPortOwner: '',
		webProxy: true,
		webProxyPort: '',
		webProxyScheme: ''
	};
}

function getBoardStatus() {
	return fs.exec(BOARD_STATUS_SCRIPT).then(function(res) {
		var status = emptyBoardStatus();

		if (!res || res.code !== 0)
			return status;

		var values = parseKeyValues(res.stdout);
		status.error = false;
		status.exists = (values.exists === '1');
		status.updated = values.updated || '';
		status.cronjob = (values.cronjob === '1');
		status.crond = (values.crond === '1');
		status.nginx = (values.nginx === '1');
		status.api = (values.api === '1');
		status.token = (values.token === '1');
		status.enabled = (values.enabled !== '0');
		status.refreshService = (values.refresh_service === '1');
		var refreshInterval = parseInt(values.refresh_interval, 10);
		status.refreshInterval = (!isNaN(refreshInterval) &&
			refreshInterval >= 1 && refreshInterval <= 1440) ? refreshInterval : 1;
		status.webPort = values.web_port || '8081';
		status.webBackend = values.web_backend || (values.nginx === '1' ? 'nginx' : 'none');
		status.webDesired = values.web_desired || '';
		status.webConflict = (values.web_conflict === '1');
		status.webPortOwner = values.web_port_owner || '';
		status.webProxy = (values.web_proxy !== '0');
		status.webProxyPort = values.web_proxy_port || '';
		status.webProxyScheme = values.web_proxy_scheme || '';
		return status;
	}).catch(function() {
		return emptyBoardStatus();
	});
}

function getBoardLocations() {
	return fs.exec(BOARD_LOCATIONS_SCRIPT).then(function(res) {
		if (!res || res.code !== 0)
			return [];

		try {
			var list = JSON.parse(res.stdout || '[]');
			return Array.isArray(list) ? list : [];
		}
		catch (e) {
			return [];
		}
	}).catch(function() {
		return [];
	});
}

function getBoardLocation() {
	return uci.load(BOARD_CONFIG).then(function() {
		return uci.get(BOARD_CONFIG, BOARD_SECTION, 'location') || '';
	}).catch(function() {
		return '';
	});
}

function normalizeApiUrl(value) {
	return String(value || '').trim().replace(/\/+$/, '');
}

function directItemizedWebUrl() {
	var host = window.location.hostname || '192.168.50.2';

	if (host.indexOf(':') !== -1 && host.charAt(0) !== '[')
		host = '[' + host + ']';

	return 'http://' + host + ':8080';
}

function getBoardApiUrl() {
	return uci.load(BOARD_CONFIG).then(function() {
		return normalizeApiUrl(uci.get(BOARD_CONFIG, BOARD_SECTION, 'api_url')) || DEFAULT_API_URL;
	}).catch(function() {
		return DEFAULT_API_URL;
	});
}

function getBoardApiInsecure() {
	return uci.load(BOARD_CONFIG).then(function() {
		return String(uci.get(BOARD_CONFIG, BOARD_SECTION, 'api_insecure') || '') === '1';
	}).catch(function() {
		return false;
	});
}

function setBadge(el, text, kind) {
	if (!el)
		return;

	el.textContent = text;
	el.style.fontWeight = '600';

	if (kind === 'ok')
		el.style.color = 'var(--success-color-high, #2e7d32)';
	else if (kind === 'off')
		el.style.color = 'var(--text-color-medium, #777)';
	else
		el.style.color = 'var(--error-color-high, #c62828)';
}

return view.extend({
	load: function() {
		return Promise.all([
			getBoardStatus(),
			getBoardLocations(),
			getBoardLocation(),
			getBoardApiUrl(),
			getBoardApiInsecure()
		]);
	},

	render: function(data) {
		var self = this;
		var boardStatus = (data && data[0]) || emptyBoardStatus();
		var boardLocations = (data && data[1]) || [];
		var configuredLocation = (data && data[2]) || '';
		var apiUrl = (data && data[3]) || DEFAULT_API_URL;
		var apiInsecure = !!(data && data[4]);

		this.savedApiUrl = apiUrl;
		this.savedApiInsecure = apiInsecure;
		this.savedBoardPort = String(boardStatus.webPort || '8081');
		this.boardPortDirty = false;
		this.boardRefreshDirty = false;
		this.pairing = false;
		this.pairPollFn = null;
		this.boardSaving = false;
		this.boardToggling = false;
		this.tokenSaving = false;

		this.nodes = {
			boardUrl: E('a', { 'id': 'itemized-kindle-url', 'target': '_blank', 'rel': 'noopener noreferrer' }),
			boardApi: E('span', { 'id': 'itemized-kindle-api' }),
			boardToken: E('span', { 'id': 'itemized-kindle-token' }),
			boardTokenInput: E('input', {
				'id': 'itemized-kindle-token-input',
				'class': 'cbi-input-text',
				'type': 'password',
				'placeholder': '粘贴 Personal API Token',
				'autocomplete': 'off',
				'spellcheck': 'false',
				'style': 'min-width: 300px'
			}),
			boardEnabled: E('span', { 'id': 'itemized-kindle-enabled' }),
			boardPage: E('span', { 'id': 'itemized-kindle-page' }),
			boardAutorefresh: E('span', { 'id': 'itemized-kindle-autorefresh' }),
			boardWeb: E('span', { 'id': 'itemized-kindle-web' }),
			boardUpdated: E('span', { 'id': 'itemized-kindle-updated' }),
			boardPort: E('input', {
				'id': 'itemized-kindle-port',
				'class': 'cbi-input-text',
				'type': 'number',
				'min': 1,
				'max': 65535,
				'value': String(boardStatus.webPort || '8081'),
				'style': 'width: 120px'
			}),
			boardRefreshInterval: E('input', {
				'id': 'itemized-kindle-refresh-interval',
				'class': 'cbi-input-text',
				'type': 'number',
				'min': 1,
				'max': 1440,
				'value': String(boardStatus.refreshInterval || 1),
				'style': 'width: 120px'
			}),
			boardApiUrl: E('input', {
				'id': 'itemized-kindle-api-url',
				'class': 'cbi-input-text',
				'type': 'text',
				'placeholder': DEFAULT_API_URL,
				'value': apiUrl,
				'style': 'min-width: 320px'
			}),
			boardApiInsecure: E('input', {
				'id': 'itemized-kindle-api-insecure',
				'class': 'cbi-input-checkbox',
				'type': 'checkbox'
			}),
			boardPair: E('div', {
				'id': 'itemized-kindle-pair',
				'style': 'margin-top: 8px; display: none'
			})
		};

		if (apiInsecure)
			this.nodes.boardApiInsecure.checked = true;

		this.nodes.boardPort.addEventListener('input', function() {
			self.boardPortDirty = true;
		});

		this.nodes.boardRefreshInterval.addEventListener('input', function() {
			self.boardRefreshDirty = true;
		});

		this.nodes.boardLocation = E('select', {
			'id': 'itemized-kindle-location',
			'class': 'cbi-input-select',
			'style': 'min-width: 300px'
		}, []);

		this.updateBoardLocationOptions(boardLocations, configuredLocation);

		this.updateBoardUrl(boardStatus.webPort || '8081');

		function actionButton(label, method, arg, style) {
			return E('button', {
				'class': 'cbi-button cbi-button-' + (style || 'action'),
				'click': ui.createHandlerFn(self, method, arg)
			}, [ label ]);
		}

		var boardRefreshButton = actionButton('立即刷新', 'handleBoardRender', null, 'action');
		boardRefreshButton.id = 'itemized-kindle-refresh';
		this.nodes.boardRefreshButton = boardRefreshButton;

		this.nodes.boardEnableButton = actionButton('启用看板', 'handleBoardEnable', null, 'apply');
		this.nodes.boardEnableButton.id = 'itemized-kindle-enable';

		this.nodes.boardDisableButton = actionButton('停用看板', 'handleBoardDisable', null, 'negative');
		this.nodes.boardDisableButton.id = 'itemized-kindle-disable';

		var boardSaveButton = actionButton('保存并刷新', 'handleBoardSave', null, 'apply');
		boardSaveButton.id = 'itemized-kindle-save';
		this.nodes.boardSaveButton = boardSaveButton;

		this.nodes.boardPairButton = actionButton(
			boardStatus.token ? '重新获取 Token' : '获取 Token',
			'handlePairStart', null, 'action');
		this.nodes.boardPairButton.id = 'itemized-kindle-pair-button';

		this.nodes.boardTokenSaveButton = actionButton('保存 Token', 'handleTokenSave', null, 'apply');
		this.nodes.boardTokenSaveButton.id = 'itemized-kindle-token-save';

		function valueRow(label, content) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td', 'style': 'width: 180px' }, [ label ]),
				E('td', { 'class': 'td' }, [ content ])
			]);
		}

		var page = E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, [ 'Itemized 冰箱看板' ]),
			E('div', { 'class': 'cbi-map-descr' }, [
				'管理冰箱看板的数据源、显示位置、端口、刷新间隔、启用状态和 Itemized API Token。'
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ '冰箱看板' ]),
				E('table', { 'class': 'table' }, [
					valueRow('访问地址', this.nodes.boardUrl),
					valueRow('数据源', this.nodes.boardApi),
					valueRow('看板状态', this.nodes.boardEnabled),
					valueRow('页面状态', this.nodes.boardPage),
					valueRow('自动刷新', this.nodes.boardAutorefresh),
					valueRow('看板 Web', this.nodes.boardWeb),
					valueRow('最近生成', this.nodes.boardUpdated),
					valueRow('看板操作', E('div', {}, [
						boardRefreshButton,
						' ',
						this.nodes.boardEnableButton,
						' ',
						this.nodes.boardDisableButton
					]))
				]),
				E('div', { 'class': 'cbi-value-description', 'style': 'margin-top: 8px' }, [
					'数据由路由器通过 Itemized HTTP API（/api/locations、/api/items?status=in_stock）读取，不访问数据库；页面按设置的刷新间隔自动刷新。',
					E('br'),
					'Kindle 端的全屏和防休眠由 Kindle 图书馆中的“冰箱看板”条目控制。',
					E('br'),
					'停用看板会停止生成并返回停用页；Nginx 不可用时自动切换 uhttpd，端口被其他程序占用时不会抢占。' +
					'Kindle 会在下次刷新时看到停用页；启用后会立即重新生成。'
				])
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ '看板设置' ]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title', 'for': 'itemized-kindle-location' }, [ '显示位置' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						this.nodes.boardLocation,
						E('div', { 'class': 'cbi-value-description' }, [
							'显示所选位置及其所有子位置；冷藏/冷冻分区由位置标记决定，标题按位置自动生成。'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title', 'for': 'itemized-kindle-api-url' }, [ 'Itemized API 地址' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						this.nodes.boardApiUrl,
						E('div', { 'class': 'cbi-value-description' }, [
							'Base URL，默认本机 http://127.0.0.1:8080；也可以填写浏览器可访问的 Itemized 地址，例如 https://192.168.50.2:9443。非回环地址也会用于 Token 配对链接。'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title', 'for': 'itemized-kindle-port' }, [ '看板端口' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						this.nodes.boardPort,
						E('div', { 'class': 'cbi-value-description' }, [
							'默认 8081。修改后会立即切换监听端口；若端口已被其他程序占用，会拒绝修改并恢复原端口。Kindle 端的看板地址也要同步修改。'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title', 'for': 'itemized-kindle-refresh-interval' }, [ '刷新间隔' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						this.nodes.boardRefreshInterval, ' 分钟',
						E('div', { 'class': 'cbi-value-description' }, [
							'看板页面自动刷新和后台重新生成数据的间隔，默认 1 分钟，范围 1–1440 分钟。'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, [ 'HTTPS 证书' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						E('label', { 'style': 'display: inline-flex; align-items: center; gap: 6px' }, [
							this.nodes.boardApiInsecure,
							'忽略证书校验（仅用于自签证书）'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, [ '保存设置' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						boardSaveButton,
						E('div', { 'class': 'cbi-value-description' }, [
							'保存显示位置、看板端口、刷新间隔和 API 地址，然后立即重新生成看板。'
						])
					])
				]),
				E('div', { 'class': 'cbi-value' }, [
					E('label', { 'class': 'cbi-value-title' }, [ 'API Token' ]),
					E('div', { 'class': 'cbi-value-field' }, [
						this.nodes.boardToken,
						' ',
						this.nodes.boardPairButton,
						E('div', { 'style': 'margin-top: 10px; display: flex; gap: 6px; align-items: center; flex-wrap: wrap' }, [
							E('span', {}, [ '直接输入：' ]),
							this.nodes.boardTokenInput,
							' ',
							this.nodes.boardTokenSaveButton
						]),
						E('div', { 'class': 'cbi-value-description' }, [
							'可以直接粘贴 Personal API Token，保存后写入 /etc/itemized-kindle/api-token（权限 600）并立即重新生成看板。',
							E('br'),
							'也可以通过 Itemized 浏览器配对获取 Token；批准后由路由器写入仅 root 可读的文件，浏览器拿不到明文。',
							E('br'),
							'配对链接优先使用 Itemized API 地址（非回环时）；否则使用反向代理检测结果，反向代理不可用时使用直连 8080。请保持本页打开；重新获取会替换本地 Token，旧 Token 如需清理可在 Itemized 的 API Tokens 中吊销。'
						]),
						this.nodes.boardPair
					])
				])
			])
		]);

		this.updateBoardStatus(boardStatus);

		if (!this.pollFn) {
			this.pollFn = L.bind(this.refreshStatus, this);
			poll.add(this.pollFn, 10);
		}

		return page;
	},

	updateBoardLocationOptions: function(locations, configuredLocation) {
		if (!this.nodes || !this.nodes.boardLocation)
			return;

		var select = this.nodes.boardLocation;
		var list = Array.isArray(locations) ? locations : [];

		this.boardLocations = list;
		select.textContent = '';

		list.forEach(function(loc) {
			var label = String(loc.path || loc.name || loc.id);

			if (loc.is_freezer)
				label += '（冷冻）';

			select.appendChild(E('option', { 'value': String(loc.id) }, [ label ]));
		});

		if (!list.length) {
			select.appendChild(E('option', { 'value': '' }, [ '无法读取位置列表' ]));
			select.value = '';
			select.disabled = true;
			return;
		}

		select.disabled = false;

		var selected = String(configuredLocation || '');
		var hasSelected = list.some(function(loc) {
			return String(loc.id) === selected;
		});

		if (!hasSelected) {
			var fallback = list.find(function(loc) {
				return String(loc.path || '') === '客厅 > 冰箱';
			});

			selected = fallback ? String(fallback.id) : String(list[0].id);
		}

		select.value = selected;
	},

	updateBoardUrl: function(port) {
		if (!this.nodes || !this.nodes.boardUrl)
			return;

		var host = window.location.hostname || '192.168.50.2';
		if (host.indexOf(':') !== -1 && host.charAt(0) !== '[')
			host = '[' + host + ']';

		this.boardUrl = 'http://' + host + ':' + String(port || '8081') + '/';
		this.nodes.boardUrl.href = this.boardUrl;
		this.nodes.boardUrl.textContent = this.boardUrl;
	},

	updateBoardStatus: function(status) {
		if (!this.nodes)
			return;

		status = status || emptyBoardStatus();
		this.latestBoardStatus = status;

		if (status.error) {
			setBadge(this.nodes.boardApi, '读取失败', 'error');
			setBadge(this.nodes.boardToken, '—', 'off');
			setBadge(this.nodes.boardEnabled, '读取失败', 'error');
			setBadge(this.nodes.boardPage, '读取失败', 'error');
			setBadge(this.nodes.boardAutorefresh, '—', 'off');
			setBadge(this.nodes.boardWeb, '读取失败', 'error');
			this.nodes.boardUpdated.textContent = '—';
			this.nodes.boardRefreshButton.disabled = true;
			this.nodes.boardEnableButton.disabled = true;
			this.nodes.boardDisableButton.disabled = true;
			return;
		}

		var boardEnabled = (status.enabled !== false);
		var refreshInterval = status.refreshInterval || 1;
		var webPort = status.webPort || '8081';
		var webBackend = status.webBackend || 'none';
		var webDesired = status.webDesired || '';
		var webConflict = !!status.webConflict;
		var webReady = !webConflict && (webBackend === 'nginx' || webBackend === 'uhttpd');

		this.updateBoardUrl(webPort);

		if (this.nodes.boardPort && !this.boardSaving && !this.boardToggling && !this.boardPortDirty) {
			this.nodes.boardPort.value = webPort;
			this.savedBoardPort = webPort;
		}

		if (this.nodes.boardRefreshInterval && !this.boardSaving && !this.boardToggling && !this.boardRefreshDirty)
			this.nodes.boardRefreshInterval.value = String(refreshInterval);

		if (status.api)
			setBadge(this.nodes.boardApi, 'API 正常', 'ok');
		else if (status.token)
			setBadge(this.nodes.boardApi, 'API 连接失败', 'error');
		else
			setBadge(this.nodes.boardApi, 'Token 未配置', 'off');

		setBadge(this.nodes.boardToken, status.token ? '已配置' : '未配置', status.token ? 'ok' : 'off');
		setBadge(this.nodes.boardEnabled, boardEnabled ? '已启用' : '已停用', boardEnabled ? 'ok' : 'off');

		if (webConflict)
			setBadge(this.nodes.boardWeb, '端口 ' + webPort + ' 被占用', 'error');
		else if (webBackend === 'nginx')
			setBadge(this.nodes.boardWeb, 'Nginx · ' + webPort, 'ok');
		else if (webBackend === 'uhttpd')
			setBadge(this.nodes.boardWeb, 'uhttpd · ' + webPort, 'ok');
		else if (webDesired === 'nginx' || webDesired === 'uhttpd')
			setBadge(this.nodes.boardWeb, '等待切换为 ' + webDesired, 'off');
		else
			setBadge(this.nodes.boardWeb, 'Web 服务不可用', 'error');

		if (!boardEnabled) {
			setBadge(this.nodes.boardPage, '已停用', 'off');
			setBadge(this.nodes.boardAutorefresh, '已停止', 'off');
		}
		else {
			setBadge(this.nodes.boardPage, status.exists ? '已生成' : '未生成', status.exists ? 'ok' : 'off');

			if (status.refreshService)
				setBadge(this.nodes.boardAutorefresh,
					refreshInterval === 1 ? '已启用（每分钟）' : '已启用（每 ' + refreshInterval + ' 分钟）', 'ok');
			else
				setBadge(this.nodes.boardAutorefresh, '异常：定时服务未运行', 'error');
		}

		this.nodes.boardUpdated.textContent = status.updated || '—';

		if (this.nodes.boardPairButton && !this.pairing)
			this.nodes.boardPairButton.textContent = status.token ? '重新获取 Token' : '获取 Token';

		var busy = this.boardToggling || this.boardSaving;
		this.nodes.boardRefreshButton.disabled = busy || !boardEnabled || !webReady;
		this.nodes.boardEnableButton.disabled = busy || boardEnabled || !webReady;
		this.nodes.boardDisableButton.disabled = busy || !boardEnabled;
	},

	refreshStatus: function() {
		return getBoardStatus().then(L.bind(function(status) {
			this.updateBoardStatus(status);
		}, this));
	},

	reloadBoardContext: function(fallbackLocation) {
		return Promise.all([ getBoardLocations(), getBoardLocation(), getBoardStatus() ]).then(L.bind(function(res) {
			this.updateBoardLocationOptions(res[0], res[1] || fallbackLocation || '');
			this.updateBoardStatus(res[2]);
		}, this));
	},

	setPairStatus: function(text) {
		if (this.nodes && this.nodes.boardPairStatus)
			this.nodes.boardPairStatus.textContent = text;
	},

	finishPairing: function(text) {
		this.pairing = false;
		this.stopPairPoll();

		if (this.nodes && this.nodes.boardPairButton)
			this.nodes.boardPairButton.disabled = false;

		if (this.latestBoardStatus && this.latestBoardStatus.token) {
			if (this.nodes && this.nodes.boardPairButton)
				this.nodes.boardPairButton.textContent = '重新获取 Token';
		}
		else if (this.nodes && this.nodes.boardPairButton) {
			this.nodes.boardPairButton.textContent = '获取 Token';
		}

		if (text)
			this.setPairStatus(text);
	},

	stopPairPoll: function() {
		if (this.pairPollFn) {
			poll.remove(this.pairPollFn);
			this.pairPollFn = null;
		}
	},

	startPairPoll: function(interval) {
		this.stopPairPoll();
		this.pairPollFn = L.bind(this.handlePairPoll, this);
		poll.add(this.pairPollFn, Math.max(2, parseInt(interval, 10) || 2));
	},

	pairBaseUrl: function(apiUrl) {
		var status = this.latestBoardStatus || {};
		var api = normalizeApiUrl(apiUrl);
		var loopback = /^https?:\/\/(127\.0\.0\.1|localhost|\[::1\])(:|\/|$)/i;
		var host = window.location.hostname || '192.168.50.2';

		if (host.indexOf(':') !== -1 && host.charAt(0) !== '[')
			host = '[' + host + ']';

		if (api && !loopback.test(api))
			return api;

		if (status.webProxy === false)
			return directItemizedWebUrl();

		if (status.webProxy === true && status.webProxyPort) {
			var scheme = status.webProxyScheme === 'http' ? 'http' : 'https';
			return scheme + '://' + host + ':' + status.webProxyPort;
		}

		return directItemizedWebUrl();
	},

	renderBoard: function(successMessage) {
		if (this.latestBoardStatus && this.latestBoardStatus.enabled === false) {
			ui.addNotification(null, E('p', {}, [ '看板当前已停用；请先启用看板。' ]), 'info');
			return;
		}

		return fs.exec(BOARD_RENDER_SCRIPT).then(L.bind(function(res) {
			if (!res || res.code !== 0) {
				var detail = res && (res.stderr || res.stdout) ? String(res.stderr || res.stdout).trim() : '';
				ui.addNotification(null, E('div', {}, [
					E('p', {}, [ '看板刷新失败（退出码 %d）'.format(res ? (res.code || 0) : -1) ]),
					detail ? E('pre', { 'style': 'white-space: pre-wrap' }, [ detail ]) : ''
				]), 'error');
				return;
			}

			ui.addNotification(null, E('p', {}, [ successMessage ]), 'info');

			return new Promise(function(resolve) {
				window.setTimeout(resolve, 500);
			}).then(L.bind(this.refreshStatus, this));
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', {}, [
				'看板刷新失败：%s'.format(err && err.message ? err.message : String(err))
			]), 'error');
		});
	},

	handleBoardRender: function() {
		return this.renderBoard('冰箱看板已重新生成。');
	},

	runBoardControl: function(script, successMessage) {
		if (this.boardToggling || this.boardSaving || this.tokenSaving)
			return;

		this.boardToggling = true;
		this.updateBoardStatus(this.latestBoardStatus || emptyBoardStatus());

		return fs.exec(script).then(L.bind(function(res) {
			if (!res || res.code !== 0) {
				var detail = res && (res.stderr || res.stdout) ? String(res.stderr || res.stdout).trim() : '';
				ui.addNotification(null, E('div', {}, [
					E('p', {}, [ '看板操作失败（退出码 %d）'.format(res ? (res.code || 0) : -1) ]),
					detail ? E('pre', { 'style': 'white-space: pre-wrap' }, [ detail ]) : ''
				]), 'error');
				return;
			}

			ui.addNotification(null, E('p', {}, [ successMessage ]), 'info');
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', {}, [
				'看板操作失败：%s'.format(err && err.message ? err.message : String(err))
			]), 'error');
		}).then(L.bind(function() {
			this.boardToggling = false;
			return this.refreshStatus().then(L.bind(function() {
				// ui.createHandlerFn() re-enables the clicked button after this
				// promise settles, so re-apply the correct enabled/disabled state
				// on the next task.
				window.setTimeout(L.bind(function() {
					if (this.latestBoardStatus)
						this.updateBoardStatus(this.latestBoardStatus);
				}, this), 50);
			}, this));
		}, this));
	},

	handleBoardEnable: function() {
		return this.runBoardControl(BOARD_ENABLE_SCRIPT, '看板已启用，冰箱看板已重新生成。');
	},

	handleBoardDisable: function() {
		return this.runBoardControl(BOARD_DISABLE_SCRIPT, '看板已停用；Kindle 将在下次刷新时显示停用页。');
	},

	handleBoardSave: function() {
		if (this.boardSaving || this.boardToggling || this.tokenSaving)
			return;

		var apiUrl = normalizeApiUrl(this.nodes.boardApiUrl.value) || DEFAULT_API_URL;
		var apiInsecure = !!this.nodes.boardApiInsecure.checked;
		var hasLocations = !!(this.boardLocations && this.boardLocations.length);
		var location = this.nodes.boardLocation ? this.nodes.boardLocation.value : '';
		var portInput = this.nodes.boardPort;
		var newPort = String(portInput ? portInput.value : '').trim();
		var portNumber = parseInt(newPort, 10);
		var refreshInput = this.nodes.boardRefreshInterval;
		var refreshRaw = String(refreshInput ? refreshInput.value : '').trim();
		var refreshInterval = parseInt(refreshRaw, 10);

		if (!/^[0-9]+$/.test(newPort) || isNaN(portNumber) || portNumber < 1 || portNumber > 65535) {
			ui.addNotification(null, E('p', {}, [ '看板端口必须是 1 到 65535 之间的整数。' ]), 'error');
			return;
		}

		newPort = String(portNumber);

		if (!/^[0-9]+$/.test(refreshRaw) || isNaN(refreshInterval) ||
			refreshInterval < 1 || refreshInterval > 1440) {
			ui.addNotification(null, E('p', {}, [
				'刷新间隔必须是 1 到 1440 之间的整数（分钟）。'
			]), 'error');
			return;
		}

		refreshInterval = String(refreshInterval);

		var oldRefreshInterval = String((this.latestBoardStatus &&
			this.latestBoardStatus.refreshInterval) || 1);
		var refreshChanged = (refreshInterval !== oldRefreshInterval);

		var oldPort = String(this.savedBoardPort ||
			(this.latestBoardStatus && this.latestBoardStatus.webPort) || '8081');
		var portChanged = (newPort !== oldPort);

		if (!/^https?:\/\/\S+$/i.test(apiUrl)) {
			ui.addNotification(null, E('p', {}, [ 'API 地址必须以 http:// 或 https:// 开头。' ]), 'error');
			return;
		}

		if (hasLocations && !location) {
			ui.addNotification(null, E('p', {}, [ '请选择显示位置。' ]), 'error');
			return;
		}

		this.boardSaving = true;
		var saveButton = this.nodes.boardSaveButton;
		if (saveButton) {
			saveButton.disabled = true;
			saveButton.textContent = '保存中…';
		}

		var portStep = Promise.resolve();

		if (portChanged) {
			portStep = fs.exec(BOARD_PORT_SCRIPT, [ newPort, oldPort ]).catch(function(err) {
				return { code: -1, stderr: err && err.message ? err.message : String(err) };
			}).then(L.bind(function(res) {
				if (!res || res.code !== 0) {
					var detail = res && (res.stderr || res.stdout) ?
						String(res.stderr || res.stdout).trim() : '';

					this.savedBoardPort = oldPort;
					this.boardPortDirty = false;
					this.nodes.boardPort.value = oldPort;
					throw new Error('看板端口 ' + newPort + ' 切换失败：' +
						(detail || ('已恢复为原端口 ' + oldPort)));
				}

				this.savedBoardPort = newPort;
				this.boardPortDirty = false;
				this.nodes.boardPort.value = newPort;
			}, this));
		}

		return portStep.then(L.bind(function() {
			return uci.load(BOARD_CONFIG).then(function() {
				if (!uci.get(BOARD_CONFIG, BOARD_SECTION))
					uci.add(BOARD_CONFIG, 'board', BOARD_SECTION);

				if (hasLocations)
					uci.set(BOARD_CONFIG, BOARD_SECTION, 'location', location);

				uci.set(BOARD_CONFIG, BOARD_SECTION, 'api_url', apiUrl);
				uci.set(BOARD_CONFIG, BOARD_SECTION, 'api_insecure', apiInsecure ? '1' : '0');
				uci.set(BOARD_CONFIG, BOARD_SECTION, 'port', newPort);
				uci.set(BOARD_CONFIG, BOARD_SECTION, 'refresh_interval', refreshInterval);
				return uci.save();
			}).then(function() {
				return uci.apply();
			}).then(L.bind(function() {
				if (!refreshChanged || !this.latestBoardStatus ||
					this.latestBoardStatus.enabled === false)
					return;

				return fs.exec(BOARD_SERVICE, [ 'restart' ]).then(function(res) {
					if (!res || res.code !== 0) {
						var detail = res && (res.stderr || res.stdout) ?
							String(res.stderr || res.stdout).trim() : '';
						throw new Error('刷新间隔已保存，但定时服务重启失败' +
							(detail ? '：' + detail : ''));
					}
				});
			}, this)).then(L.bind(function() {
				this.savedApiUrl = apiUrl;
				this.savedApiInsecure = apiInsecure;
				this.savedBoardPort = newPort;
				this.boardPortDirty = false;
				this.nodes.boardApiUrl.value = apiUrl;
				this.nodes.boardPort.value = newPort;
				this.boardRefreshDirty = false;
				this.nodes.boardRefreshInterval.value = refreshInterval;

				return this.reloadBoardContext(location).then(L.bind(function() {
					var status = this.latestBoardStatus;
					var webReady = status && !status.webConflict &&
						(status.webBackend === 'nginx' || status.webBackend === 'uhttpd');

					if (status && status.enabled === false) {
						ui.addNotification(null, E('p', {}, [
							'看板设置已保存；看板当前已停用。'
						]), 'info');
						return;
					}

					if (!webReady) {
						ui.addNotification(null, E('p', {}, [
							'看板设置已保存；看板 Web 当前不可用，未重新生成页面。'
						]), 'info');
						return;
					}

					if (!status || !status.token) {
						ui.addNotification(null, E('p', {}, [
							'看板设置已保存；请先获取 Itemized API Token，再生成看板。'
						]), 'info');
						return;
					}

					return this.renderBoard('看板设置已保存，冰箱看板已重新生成。');
				}, this));
			}, this));
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', {}, [
				'保存看板设置失败：%s'.format(err && err.message ? err.message : String(err))
			]), 'error');
		}).then(L.bind(function() {
			this.boardSaving = false;
			if (saveButton) {
				saveButton.disabled = false;
				saveButton.textContent = '保存并刷新';
			}
		}, this));
	},

	handleTokenSave: function() {
		if (this.tokenSaving || this.boardSaving || this.boardToggling)
			return;

		if (this.pairing) {
			ui.addNotification(null, E('p', {}, [
				'正在配对中，请等待配对结束或稍后重试。'
			]), 'error');
			return;
		}

		var input = this.nodes.boardTokenInput;
		var token = String(input ? input.value : '').trim();

		if (!token) {
			ui.addNotification(null, E('p', {}, [ '请输入 Itemized Personal API Token。' ]), 'error');
			return;
		}

		if (/\s/.test(token)) {
			ui.addNotification(null, E('p', {}, [ 'Token 不能包含空白字符。' ]), 'error');
			return;
		}

		this.tokenSaving = true;
		if (input)
			input.disabled = true;

		var saveButton = this.nodes.boardTokenSaveButton;
		if (saveButton) {
			saveButton.disabled = true;
			saveButton.textContent = '保存中…';
		}

		return fs.write(BOARD_TOKEN_TEMP, token, 384).then(L.bind(function() {
			return fs.exec(BOARD_TOKEN_SCRIPT);
		}, this)).then(L.bind(function(res) {
			if (!res || res.code !== 0) {
				var detail = res && (res.stderr || res.stdout) ? String(res.stderr || res.stdout).trim() : '';
				throw new Error(detail || 'Token 保存失败');
			}

			if (input)
				input.value = '';

			return this.refreshStatus().then(L.bind(function() {
				if (this.latestBoardStatus && this.latestBoardStatus.enabled === false) {
					ui.addNotification(null, E('p', {}, [
						'Itemized API Token 已保存；看板当前已停用。'
					]), 'info');
					return;
				}

				return this.renderBoard('Itemized API Token 已保存，冰箱看板已重新生成。');
			}, this));
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', {}, [
				'保存 Token 失败：%s'.format(err && err.message ? err.message : String(err))
			]), 'error');
		}).then(L.bind(function() {
			this.tokenSaving = false;
			if (input)
				input.disabled = false;
			if (saveButton) {
				saveButton.disabled = false;
				saveButton.textContent = '保存 Token';
			}
		}, this));
	},

	handlePairStart: function() {
		if (this.pairing || this.boardSaving || this.boardToggling || this.tokenSaving)
			return;

		var apiUrl = normalizeApiUrl(this.nodes.boardApiUrl.value) || DEFAULT_API_URL;
		var apiInsecure = !!this.nodes.boardApiInsecure.checked;

		if (apiUrl !== this.savedApiUrl || apiInsecure !== this.savedApiInsecure) {
			ui.addNotification(null, E('p', {}, [
				'API 地址设置已修改，请先点击“保存并刷新”再获取 Token。'
			]), 'error');
			return;
		}

		this.nodes.boardPairButton.disabled = true;
		this.nodes.boardPair.textContent = '';
		this.nodes.boardPair.style.display = 'block';
		this.nodes.boardPair.appendChild(E('div', {}, [ '正在向 Itemized 请求配对…' ]));

		return fs.exec(BOARD_PAIR_START_SCRIPT).then(L.bind(function(res) {
			if (!res || res.code !== 0) {
				var detail = res && (res.stderr || res.stdout) ? String(res.stderr || res.stdout).trim() : '';
				throw new Error(detail || '无法发起 Itemized 配对');
			}

			var values = parseKeyValues(res.stdout);
			var code = values.user_code || '';
			var path = values.verification_path || '';
			var expires = parseInt(values.expires_in, 10);

			if (!code || !path)
				throw new Error('Itemized 未返回配对地址');

			var base = this.pairBaseUrl(this.savedApiUrl);
			var link = '';

			if (/^https?:\/\//i.test(path))
				link = path;
			else if (base)
				link = base + (path.charAt(0) === '/' ? path : '/' + path);

			var box = this.nodes.boardPair;
			box.textContent = '';
			box.appendChild(E('div', {}, [ '在 Itemized 中登录并批准配对：' ]));

			if (link)
				box.appendChild(E('div', { 'style': 'margin: 4px 0' }, [
					E('a', { 'href': link, 'target': '_blank', 'rel': 'noopener noreferrer' }, [ link ])
				]));
			else
				box.appendChild(E('div', { 'style': 'margin: 4px 0' }, [
					E('code', {}, [ path ])
				]));

			if (code)
				box.appendChild(E('div', {}, [ '配对码：', E('code', {}, [ code ]) ]));

			this.nodes.boardPairStatus = E('span', {}, [ '等待批准…请保持本页打开。' ]);
			box.appendChild(E('div', { 'style': 'margin-top: 6px' }, [ this.nodes.boardPairStatus ]));

			this.pairing = true;
			this.pairingExpiresAt = Date.now() + ((isNaN(expires) ? 300 : expires) + 75) * 1000;
			this.nodes.boardPairButton.textContent = '等待批准…';
			this.startPairPoll(values.interval);
		}, this)).catch(L.bind(function(err) {
			this.finishPairing();
			var box = this.nodes.boardPair;
			box.textContent = '';
			box.appendChild(E('div', {}, [
				'获取 Token 失败：%s'.format(err && err.message ? err.message : String(err))
			]));
		}, this));
	},

	handlePairPoll: function() {
		if (!this.pairing)
			return;

		if (Date.now() > this.pairingExpiresAt) {
			this.finishPairing('配对已过期，请重新获取 Token。');
			return;
		}

		return fs.exec(BOARD_PAIR_POLL_SCRIPT).then(L.bind(function(res) {
			if (!this.pairing)
				return;

			var values = parseKeyValues(res && res.stdout);
			var status = values.status || 'error';

			if (status === 'pending' || status === 'approving') {
				this.setPairStatus('等待批准…请保持本页打开。');
				return;
			}

			if (status === 'approved') {
				this.setPairStatus('已批准，Token 已保存。');
				this.finishPairing();
				this.nodes.boardPairButton.textContent = '重新获取 Token';

				return this.reloadBoardContext().then(L.bind(function() {
					if (!this.latestBoardStatus || this.latestBoardStatus.enabled === false) {
						ui.addNotification(null, E('p', {}, [
							'Itemized API Token 已保存；看板当前已停用。'
						]), 'info');
						return;
					}

					return this.renderBoard('Itemized API Token 已保存，冰箱看板已重新生成。');
				}, this));
			}

			var messages = {
				denied: '配对已被拒绝，可以重新获取 Token。',
				expired: '配对已过期，请重新获取 Token。',
				missing: '配对请求已不存在，请重新获取 Token。'
			};

			if (status === 'error')
				messages.error = values.message || '配对检查失败，请重试。';

			this.finishPairing(messages[status] || messages.error || '配对失败。');
		}, this)).catch(L.bind(function(err) {
			if (this.pairing)
				this.finishPairing('配对检查失败：%s'.format(err && err.message ? err.message : String(err)));
		}, this));
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
