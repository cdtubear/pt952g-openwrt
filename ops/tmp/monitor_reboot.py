import serial, time
out = open('ops/tmp/reboot_monitor.txt', 'w', buffering=1)
s = serial.Serial('COM16', 115200, bytesize=8, parity='N', stopbits=1, timeout=0.05)
s.dtr = False; s.rts = False
t = time.time()
boot_count = 0
while time.time() - t < 150:
    if s.in_waiting:
        txt = s.read(s.in_waiting).decode('ascii', 'replace')
        out.write(txt)
        if 'U-Boot 2011' in txt:
            boot_count += 1
            out.write(f'\n=== [t={time.time()-t:.0f}s] U-Boot appearance #{boot_count} ===\n')
        if 'procd: - early -' in txt or 'init: - watchdog -' in txt:
            out.write(f'\n=== [t={time.time()-t:.0f}s] kernel/userspace boot ===\n')
    time.sleep(0.02)
s.close()
out.write(f'\n=== MONITOR DONE, U-Boot count={boot_count} ===\n')
out.close()
