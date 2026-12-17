import serial,time
out=open('ops/tmp/wifiup_crash.txt','w',buffering=1)
s=serial.Serial('COM16',115200,bytesize=8,parity='N',stopbits=1,timeout=0.05)
s.dtr=False;s.rts=False
def drain():
    b=b''
    while s.in_waiting:
        b+=s.read(s.in_waiting)
        time.sleep(0.01)
    return b.decode('ascii','replace')
t=time.time(); fired=False; n=0
while time.time()-t<45:
    txt=drain()
    if txt: out.write(txt); n+=len(txt)
    el=time.time()-t
    if el>3 and not fired:
        out.write('\n===== FIRING wifi up at %.0fs =====\n'%el)
        s.write(b'wifi up\r')
        fired=True
    time.sleep(0.02)
s.close(); out.close(); print('bytes=%d fired=%s'%(n,fired))
