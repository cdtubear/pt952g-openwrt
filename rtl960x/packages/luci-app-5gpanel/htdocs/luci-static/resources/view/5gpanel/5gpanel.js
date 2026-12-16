'use strict';
'require view';

/*
 * 5G 随身 WiFi 管理面板
 * 设备的 socat 转发:  8080 -> 192.168.9.1:80   9528 -> 192.168.9.1:9527
 * 本页 iframe 加载本地转发端口, 使 PC (192.168.1.x) 能访问 5G 棒 (WAN 侧 192.168.9.1) 的管理页.
 */
return view.extend({
	render() {
		return E([
			E('h2', {}, _('5G 随身 WiFi 管理面板')),
			E('p', {'class': 'cbi-help'},
			  _('通过本机端口转发访问 5G 棒管理页。若显示空白，请确认 5G 棒已插入并获取到 192.168.9.x 地址。')),
			E('div', {'class': 'cbi-section'}, [
				E('div', {'class': 'cbi-section-node'}, [
					E('h3', {}, _('管理页面 (端口 80)')),
					E('iframe', {
						'src': 'http://' + window.location.hostname + ':8080/',
						'style': 'width:100%;height:520px;border:1px solid #ccc;border-radius:6px;background:#fff',
						'loading': 'lazy'
					})
				]),
				E('div', {'class': 'cbi-section-node'}, [
					E('h3', {}, _('高级设置 (端口 9527)')),
					E('iframe', {
						'src': 'http://' + window.location.hostname + ':9528/',
						'style': 'width:100%;height:520px;border:1px solid #ccc;border-radius:6px;background:#fff',
						'loading': 'lazy'
					})
				]),
				E('div', {'class': 'cbi-section-node'}, [
					E('p', {'class': 'cbi-help'},
					  _('也可在新窗口直接打开: ')),
					E('a', {'href': 'http://' + window.location.hostname + ':8080/', 'target': '_blank'}, 'Port 80'),
					E('span', {}, ' | '),
					E('a', {'href': 'http://' + window.location.hostname + ':9528/', 'target': '_blank'}, 'Port 9527')
				])
			])
		]);
	}
});
