#!/bin/sh
set -eu
say -v Daniel -r 160 -o britain.wav --data-format=LEI16@16000 --file-format=WAVE 'Please ask Fiona to send the blue folder to Bristol on Friday.'
say -v Samantha -r 165 -o america.wav --data-format=LEI16@16000 --file-format=WAVE 'Do not cancel the meeting with Martin in Boston tomorrow.'
say -v Daniel -r 180 -o noisy.wav --data-format=LEI16@16000 --file-format=WAVE 'Olivia will bring the annual report to London on Monday.'
python3 - <<'PY'
import array, math, random, wave
r=random.Random(1234)
with wave.open("noisy.wav","rb") as f:
    p=f.getparams()
    samples=array.array('h',f.readframes(f.getnframes()))
rms=math.sqrt(sum(x*x for x in samples)/len(samples))
noise=rms/10**(12/20)
with wave.open("noisy.wav","wb") as f:
    f.setparams(p)
    f.writeframes(array.array('h',(round(max(-32768,min(32767,x+r.gauss(0,noise)))) for x in samples)).tobytes())
PY
