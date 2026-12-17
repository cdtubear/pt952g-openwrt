import serial,time
out=open('ops/tmp/boot_log5.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
t=time.time(); n=0; marks=[]
while time.time()-t<300:
    if s.in_waiting:
        b=s.read(s.in_waiting)
        txt=b.decode('ascii','replace')
        out.write(txt); n+=len(b)
        if 'U-Boot 2011' in txt or 'Hit any key' in txt:
            marks.append('%.0fs'%(time.time()-t))
    time.sleep(0.01)
s.close();out.close();print('done bytes=%d marks=%s'%(n,marks))
