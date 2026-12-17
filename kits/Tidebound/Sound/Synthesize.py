"""Rebuild Tidebound's original audio palette from scratch with Python, numpy and scipy."""
from pathlib import Path
import csv
import numpy as np
from scipy.signal import sosfilt, butter, fftconvolve, resample_poly
from scipy.io import wavfile

OUT = Path(__file__).resolve().parent
SR = 48000
rng = np.random.default_rng(706)
T = 2 * np.pi
notes = (293.665,369.994,440,493.883,587.33,739.989,880,987.767,1174.66,1479.98,1760,1975.53,2349.32)
manifest = []

def time(duration):
    return np.arange(round(duration * SR)) / SR

def soft(t, attack, release):
    return np.sin(np.minimum(1,t/attack)*np.pi/2)**2 * np.sin(np.minimum(1,(t[-1]-t)/release)*np.pi/2)**2

def osc(hz):
    return np.sin(T / SR * np.cumsum(hz))

def filtered(samples,lo,hi):
    return sosfilt(butter(3,[lo,hi],btype='bandpass',fs=SR,output='sos'),samples)

def noise(t,lo,hi):
    y = filtered(rng.normal(size=len(t)),lo,hi)
    return y / np.std(y)

def add(dest,at,src,vol):
    start = round(at * SR)
    count = min(len(src),len(dest)-start)
    dest[start:start+count] += vol*src[:count]

def tone(d,f0,f1,start=.002,end=.04,fall=4,curve=1,partial=.12):
    t=time(d)
    phase=T/SR*np.cumsum(f0+(f1-f0)*(t/d)**curve)
    return (np.sin(phase)+partial*np.sin(phase*2.001))*soft(t,start,end)*np.exp(-t*fall/d)

def pearl(f,d):
    t=time(d)
    p = f*T*t + .034*np.sin(6.5*T*t)
    body = np.sin(p) + .24*np.sin(2.001*p)*np.exp(-t*11) + .13*np.sin(3.032*p)*np.exp(-t*14)
    strike = .24*np.sin(5.18*p)*np.exp(-t*52)+.08*noise(t,1700,5600)*np.exp(-t*132)
    return (body + strike)*soft(t,.0025,.028)*np.exp(-3.6*t/d)

def bubbles(dest,start,end,n,freq,vol):
    for at in sorted(rng.uniform(start,end,n)):
        f0=rng.uniform(.65,1.8)*freq
        d=rng.uniform(.022,.073)
        add(dest,at,tone(d,f0,f0*1.9,.0018,.011,3.3,.65),vol*rng.uniform(.24,1))

def wash(d,lo,hi,peak=.4):
    t=time(d)
    return noise(t,lo,hi)*soft(t,d*peak,d*(1-peak))

def space(x,amount):
    t=time(.35)
    ir=noise(t,420,6600)*np.exp(-22*t)*soft(t,.012,.025)
    ir/=np.sqrt(np.sum(ir**2))
    return x+amount*fftconvolve(x,ir)[:len(x)]

def save(name,d,x,target,peak,description,room=.10,loop=False):
    assert len(x)==round(d*SR)
    if not loop:
        x=space(x,room)
        x=sosfilt(butter(2,50,fs=SR,btype='highpass',output='sos'),x)
        x*=soft(time(d),.00055,min(.056,d*.12))
    x-=x.mean()
    x=np.tanh(x*(10**(target/20))/np.sqrt(np.mean(x*x)))
    x*=min(1,10**(peak/20)/np.max(abs(x)))
    if not loop:
        x[0]=x[-1]=0
    raw=np.rint(x*32767).astype('<i2')
    path=OUT/(name+'.wav')
    wavfile.write(path,SR,raw)
    rate,decoded=wavfile.read(path)
    assert rate==SR and decoded.ndim==1 and np.array_equal(raw,decoded)
    decoded=decoded / 32768
    rms=20*np.log10(np.sqrt(np.mean(decoded**2)))
    true=20*np.log10(abs(resample_poly(decoded,4,1)).max())
    assert -50 < rms and true < -2
    if loop:
        assert abs(decoded[-1]-decoded[0]) < 4*np.std(np.diff(decoded))
        assert abs(decoded[0]-decoded[-1])<.02
    else:
        assert abs(decoded[-1])+abs(decoded[0])==0
    manifest.append((path.name,d,'yes' if loop else 'no',round(rms,1),round(true,1),description))
    print(name,round(rms,2),round(true,2))

def empty(sec):
    return np.zeros(round(sec*SR))

x=empty(.12)
add(x,0,tone(.072,1020,560,.001,.01,4,.46),.70)
add(x,.009,pearl(notes[7],.09),.28)
add(x,.001,wash(.02,1200,4300,.1),.12)
save('Tap',.12,x,-24,-9,'Button press',.04)

x=empty(.18)
add(x,0,wash(.148,450,3200,.31),.17)
add(x,.019,tone(.105,290,710,.004,.019,2.8,.55),.54)
add(x,.055,tone(.086,540,1080,.003,.019,3.6,.63),.33)
save('Move',.18,x,-24,-9,'Bait changes lane',.10)

x=empty(.27)
add(x,0,pearl(notes[4],.16),.9)
add(x,.062,pearl(notes[6],.20),.8)
bubbles(x,.005,.08,3,830,.21)
save('Select',.27,x,-22,-8,'Add specimen to a fusion slot',.12)

x=empty(.42)
add(x,0,pearl(notes[5],.24),.75)
add(x,.062,pearl(notes[8],.33),.65)
add(x,.127,pearl(notes[10],.21),.25)
bubbles(x,.018,.092,4,650,.18)
save('Clear',.42,x,-22,-7,'Safe pass through a wave',.16)

x=empty(.36)
add(x,0,tone(.29,248,61,.001,.045,4,.22,.4),1)
add(x,.006,tone(.102,530,93,.001,.015,4,.42,.35),.52)
add(x,0,wash(.26,170,1600,.045),.39)
add(x,.013,wash(.13,1350,5300,.07),.16)
bubbles(x,.055,.27,10,380,.28)
save('Hit',.36,x,-20,-5,'Hazard collision',.07)

x=empty(.33)
for at,level in [(0,.82),(.075,1.0)]:
    add(x,at,tone(.114,740,118,.001,.024,4,.24,.41),level)
    add(x,at,wash(.049,800,6800,.025),.30*level)
add(x,.072,tone(.237,325,144,.002,.045,5,.29),.76)
add(x,.085,wash(.18,210,2050,.12),.17)
bubbles(x,.11,.24,5,700,.22)
save('Bite',.33,x,-20,-5,'Bite input and jaw snap',.11)

x=empty(.65)
add(x,0,tone(.31,449,349,.01,.03,3.5,.9,.16),.67)
add(x,.15,tone(.43,311,193,.011,.05,3,.74,.24),.79)
add(x,.06,wash(.50,160,1500,.34),.08)
bubbles(x,.17,.42,6,330,.18)
save('Miss',.65,x,-23,-8,'Lost bonus, base catch retained',.17)

x=empty(.90)
t=time(.86)
add(x,0,wash(.86,115,750,.37),.24)
add(x,0,wash(.78,520,2200,.55),.075)
add(x,.04,osc(160+370*(t/.86)**1.4)*soft(t,.23,.53),.19)
bubbles(x,.02,.77,30,585,.23)
save('Rush',.90,x,-23,-7,'Underwater entry',.16)

x=empty(1.70)
for j,n in enumerate([0,2,5,7,8]):
    at=[0,.085,.17,.285,.46][j]
    add(x,at,pearl(notes[n],.5 if j<4 else 1.05),[1,.75,.71,.65,.85][j])
for n in [0,2,5]:
    add(x,.46,pearl(notes[n],.94),.30)
add(x,.459,tone(.77,243,147,.004,.06,4.4,.08,.22),.68)
add(x,.40,wash(.48,1800,8500,.22),.055)
bubbles(x,.36,.73,10,900,.13)
save('Win',1.70,x,-21,-5,'Bait Run bonus confirmed',.20)

x=empty(1.60)
t=time(1.6); r=t/1.6
shape=soft(t,.28,.117)*(.25+.75*r)
x+=(osc(100+207*r**1.5)+.5*osc(150+311*r**1.5))*shape*(.75+.25*np.cos(T*(3*t+4*t*t)))*.53
x+=noise(t,530,4230)*shape*.126
for at,n in zip([.02,.31,.55,.76,.94,1.10,1.23,1.34,1.43],[0,2,4,5,6,7,8,9,10]):
    add(x,at,pearl(notes[n],.35),.69)
bubbles(x,.10,1.39,14,550,.23)
save('Charge',1.60,x,-20,-5,'Three specimens spiral inward',.21)

x=empty(2.30)
for at,n in [(0,0),(.025,2),(.054,5),(.098,8),(.17,10),(.24,12)]:
    add(x,at,pearl(notes[n],1.46),1.08 if n<8 else .54)
for j,n in enumerate([10,9,8,6,5,4,2,4,5,6,8]):
    add(x,.4+.090*j,pearl(notes[n],.68),.28-.011*j)
add(x,0,tone(.95,285,105,.005,.065,4.9,.084,.22),1.56)
add(x,.025,wash(1.16,170,1600,.042),.30)
add(x,0,wash(1.31,2000,8600,.018),.15)
t=time(2.15)
for f in notes[:3]:
    add(x,0,osc(f*.50+.42*np.sin(T*3*t))*soft(t,.35,1.7),.24)
bubbles(x,.05,1.1,22,960,.27)
save('Fusion',2.30,x,-20,-4,'New evolution reveal',.26)

# Fourier-locked frequencies and wrapped transients preserve phase at the loop point.
t=time(8)
x=empty(8)
for j,(f,amp) in enumerate([(73.375,.16),(110,.13),(146.875,.17),(147.125,.10),(220,.06),(293.625,.043),(440,.035)]):
    x+=np.sin(T*f*t+j+.16*np.sin(T*t/8))*(.69+.28*np.sin(T*(1+j%3)*t/8+j))*amp
freq=np.fft.rfftfreq(len(x),1/SR)
bed=np.fft.irfft(np.fft.rfft(rng.normal(size=len(x))) * np.exp(-.5*((freq-480)/310)**2) * np.minimum(1,freq/180)**3)
x+=bed/np.std(bed)*.048*(.78+.21*np.cos(T*t/4))
for j in range(17):
    v=empty(8)
    add(v,0,tone(.14,rng.uniform(251,700),rng.uniform(810,1410),.013,.029,3,.56),rng.uniform(.027,.067))
    x+=np.roll(v,int(rng.uniform(0,len(v))))
save('LabLoop',8,x,-32,-18,'Optional quiet proximity ambience',loop=True)
with (OUT/'Sound-Map.csv').open('w',newline='') as f:
    w=csv.writer(f)
    w.writerow(['File','Seconds','Loop','RMS dBFS','4x peak dBTP','Trigger'])
    w.writerows(manifest)
