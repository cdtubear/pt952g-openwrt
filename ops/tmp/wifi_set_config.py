#!/usr/bin/env python3
import paramiko, time
c=paramiko.SSHClient(); c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect('192.168.5.1',username='root',password='password',allow_agent=False,look_for_keys=False,timeout=12)
def run(cmd,t=25):
    i,o,e=c.exec_command(cmd,timeout=t); return o.read().decode(errors='replace').strip()

cfg = """config wifi-device 'radio0'
	option type 'mac80211'
	option path '18b20000.pcie/pci0000:00/0000:00:01.0'
	option band '2g'
	option channel '1'
	option htmode 'HT20'
	option country 'CN'
	option disabled '0'

config wifi-iface 'default_radio0'
	option device 'radio0'
	option network 'lan'
	option mode 'ap'
	option ssid 'PT952G-WiFi'
	option encryption 'none'
	option disabled '0'
"""
# stream write via exec channel (dropbear has no sftp)
chan = c.get_transport().open_session()
chan.exec_command('cat > /etc/config/wireless')
chan.sendall(cfg.encode())
chan.shutdown_write()
rc = chan.recv_exit_status()
chan.close()
print('write rc=', rc)
print('=== file ===')
print(run('wc -c /etc/config/wireless; head -5 /etc/config/wireless'))
print('=== uci show ===')
print(run('uci show wireless'))
print('=== wifi up ===')
print(run('wifi up 2>&1', t=30))
time.sleep(6)
print('=== iw dev ===')
print(run('iw dev 2>/dev/null'))
print('=== wlan link ===')
print(run('ip link show|grep -i wlan||echo NONE'))
c.close()
