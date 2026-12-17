import serial,time
out=open('ops/tmp/reboot_capture.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
# send a few newlines to kick console
s.write(b'\n\n')
t=time.time(); n=0
while time.time()-t<12:
    if s.in_waiting:
        b=s.read(s.in_waiting); out.write(b.decode('ascii','replace')); n+=len(b)
    time.sleep(0.01)
s.close(); out.close(); print('bytes=%d'%n)
