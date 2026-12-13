import glob, os, wave, sys
import numpy as np
from PIL import Image, ImageDraw
files = sorted(glob.glob(sys.argv[1] + '/*.wav'))
rows = []
for f in files:
    w = wave.open(f); sr = w.getframerate()
    a = np.frombuffer(w.readframes(w.getnframes()), dtype='<i2').astype(float) / 32768
    n = 512; hop = 128
    frames = [a[i:i+n] * np.hanning(n) for i in range(0, max(1, len(a)-n), hop)]
    S = np.abs(np.fft.rfft(np.array(frames), axis=1)).T
    S = 20*np.log10(S + 1e-6); S = np.clip((S + 80) / 80, 0, 1)
    img = Image.fromarray((255*(1-S[::-1])).astype(np.uint8)).resize((600, 120))
    wav = Image.new('L', (600, 60), 255); d = ImageDraw.Draw(wav)
    step = max(1, len(a)//600)
    for x in range(600):
        seg = a[x*step:(x+1)*step]
        if len(seg): d.line([(x, 30-29*seg.max()), (x, 30-29*seg.min())], fill=0)
    row = Image.new('L', (760, 180), 255); row.paste(img, (160, 0)); row.paste(wav, (160, 120))
    ImageDraw.Draw(row).text((5, 80), os.path.basename(f) + f' {len(a)/sr:.2f}s', fill=0)
    rows.append(row)
out = Image.new('L', (760, 180*len(rows)), 255)
for i, r in enumerate(rows): out.paste(r, (0, 180*i))
out.save(sys.argv[2])
