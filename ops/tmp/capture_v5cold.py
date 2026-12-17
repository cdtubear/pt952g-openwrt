import serial,time
out=open('ops/tmp/v5cold_log.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
t=time.time(); n=0
while time.time()-t<90:
    if s.in_waiting:
        b=s.read(s.in_waiting); txt=b.decode('ascii','replace')
        out.write(txt); n+=len(b)
    time.sleep(0.01)
s.close(); out.close(); print('bytes=%d'%n)
