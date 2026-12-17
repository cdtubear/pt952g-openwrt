import serial,time
out=open('ops/tmp/boot_log2.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
t=time.time()
while time.time()-t<45:
    if s.in_waiting:
        out.write(s.read(s.in_waiting).decode('ascii','replace'))
    time.sleep(0.01)
s.close();out.close();print('done')
