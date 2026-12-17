import serial, time
out = open('ops/tmp/uboot_capture2.txt', 'w', buffering=1)
s = serial.Serial('COM16', 115200, bytesize=8, parity='N', stopbits=1, timeout=0.05)
s.dtr = False; s.rts = False
t = time.time(); got = False
while time.time() - t < 180:
    if s.in_waiting:
        txt = s.read(s.in_waiting).decode('ascii', 'replace')
        out.write(txt)
        if '9607C/9603C#' in txt:
            got = True
    s.write(b' '); s.write(b'\x03')
    time.sleep(0.01)
s.close()
out.write(f'\n=== GOT_UBOOT={got} ===\n'); out.close()
