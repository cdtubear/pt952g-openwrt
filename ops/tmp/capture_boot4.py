import serial,time
out=open('ops/tmp/boot_log4.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
t=time.time(); n=0
while time.time()-t<180:
    if s.in_waiting:
        b=s.read(s.in_waiting)
        out.write(b.decode('ascii','replace')); n+=len(b)
    time.sleep(0.01)
s.close();out.close();print('done bytes=%d'%n)
