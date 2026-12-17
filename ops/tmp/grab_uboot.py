import serial, time
out = open('ops/tmp/uboot_capture.txt', 'w', buffering=1)
try:
    s = serial.Serial('COM16', 115200, bytesize=8, parity='N', stopbits=1, timeout=0.05)
    s.dtr = False; s.rts = False
except Exception as e:
    out.write(f'OPEN FAIL {e}\n'); out.close(); raise
t = time.time(); got = False
while time.time() - t < 180:
    if s.in_waiting:
        b = s.read(s.in_waiting)
        txt = b.decode('ascii', 'replace')
        out.write(txt)
        if '9607C/9603C#' in txt or ('U-Boot' in txt and 'autoboot' in txt):
            got = True
    # spam space + ctrl-c to interrupt autoboot window
    s.write(b' ')
    s.write(b'\x03')
    time.sleep(0.01)
s.close()
out.write(f'\n=== GOT_UBOOT={got} ===\n')
out.close()
