'use strict';
'require view';
'require ui';

/*
 * 5G 随身 WiFi 管理面板 — tab 切换版
 * socat 转发: 8080 -> 192.168.9.1:80   9528 -> 192.168.9.1:9527
 * iframe 只在切换到对应 tab 时才加载 src, 避免两个管理页同时运行占资源.
 */
return view.extend({
	render() {
		const host = window.location.hostname;
		const pages = [
			{ id: 'p80',   title: _('管理页面 (80)'),     url: 'http://' + host + ':8080/' },
			{ id: 'p9527', title: _('高级设置 (9527)'), url: 'http://' + host + ':9528/' }
		];

		const tabs = E('div', { 'class': 'cbi-tabmenu' });
		const panes = E('div');
		const frames = {};
		let active = null;

		function show(id) {
			if (active === id) return;
			active = id;
			pages.forEach((p) => {
				const btn = tabs.querySelector('[data-tab="' + p.id + '"]');
				const pane = panes.querySelector('[data-pane="' + p.id + '"]');
				if (!btn || !pane) return;
				if (p.id === id) {
					btn.classList.add('cbi-tab-active');
					pane.style.display = '';
					if (!frames[p.id].src) frames[p.id].src = p.url;   // lazy load
				} else {
					btn.classList.remove('cbi-tab-active');
					pane.style.display = 'none';
				}
			});
		}

		pages.forEach((p, i) => {
			const btn = E('button', {
				'class': 'cbi-button' + (i === 0 ? ' cbi-tab-active' : ''),
				'type': 'button',
				'data-tab': p.id
			}, p.title);
			btn.addEventListener('click', () => show(p.id));
			tabs.appendChild(btn);

			frames[p.id] = E('iframe', {
				'style': 'width:100%;height:calc(100vh - 210px);min-height:600px;border:1px solid #ccc;border-radius:6px;background:#fff',
				'loading': 'lazy'
			});
			const pane = E('div', {
				'data-pane': p.id,
				'style': i === 0 ? '' : 'display:none'
			}, frames[p.id]);
			panes.appendChild(pane);
		});

		show(pages[0].id);   // load the first tab's iframe

		return E([
			E('h2', {}, _('5G 随身 WiFi 管理面板')),
			E('p', { 'class': 'cbi-help' },
			  _('切换标签访问 5G 棒的两个管理页面。若显示空白，请确认 5G 棒已插入并获取到 192.168.9.x 地址。')),
			tabs,
			panes,
			E('p', { 'class': 'cbi-help', 'style': 'margin-top:8px' }, [
				_('新窗口打开: '),
				E('a', { 'href': pages[0].url, 'target': '_blank' }, 'Port 80'),
				E('span', {}, ' | '),
				E('a', { 'href': pages[1].url, 'target': '_blank' }, 'Port 9527')
			])
		]);
	},

	handleSaveApply: false,
	handleSave: false,
	handleReset: false
});
