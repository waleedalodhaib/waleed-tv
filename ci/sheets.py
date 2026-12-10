"""Shrink the screenshots and make 2x2 sheets, so they are quick to look at."""
import glob, os
from PIL import Image
os.makedirs('out', exist_ok=True)
files = sorted(glob.glob('shots/*.png'))
small = []
for f in files:
    im = Image.open(f).convert('RGB')
    im.thumbnail((1280, 720))
    name = os.path.basename(f)[:-4]
    im.save(f'out/{name}.jpg', quality=82)
    small.append((name, im))
for i in range(0, len(small), 4):
    sheet = Image.new('RGB', (1568, 882), (40, 40, 40))
    for k, (name, im) in enumerate(small[i:i + 4]):
        t = im.copy(); t.thumbnail((780, 438))
        sheet.paste(t, ((k % 2) * 788, (k // 2) * 444))
    sheet.save(f'out/sheet{i // 4 + 1}.jpg', quality=80)
print(len(small), 'shots')
