"""Generate original StoryLeaf app icon in all native scaffold sizes."""
from PIL import Image,ImageDraw
from pathlib import Path
import json
s=1024
im=Image.new('RGB',(s,s),'#244735')
d=ImageDraw.Draw(im)
# Gentle cloth-color frame and open-book silhouette.
d.rounded_rectangle((56,56,968,968),radius=170,fill='#345B43')
d.polygon([(510,310),(260,218),(150,252),(150,720),(280,706),(512,805)],fill='#E4D9BD')
d.polygon([(514,310),(760,218),(874,252),(874,720),(745,706),(512,805)],fill='#CBC6A8')
d.polygon([(510,310),(246,247),(175,282),(175,678),(280,657),(510,751)],fill='#FFF3D7')
d.polygon([(514,310),(778,247),(849,282),(849,678),(744,657),(514,751)],fill='#F2E6CA')
d.line((512,320,512,755),fill='#A59B79',width=10)
# A leaf rising from book spine (no words, no external art).
d.ellipse((397,360,664,586),fill='#86AD76')
d.polygon([(632,388),(711,309),(683,468),(609,565),(513,614),(513,543)],fill='#9DC48C')
d.line((475,600,660,396),fill='#315C42',width=20)
d.line((567,496,637,495),fill='#315C42',width=10)
for p in Path('android/app/src/main/res').glob('mipmap-*/ic_launcher.png'):
 size={'mdpi':48,'hdpi':72,'xhdpi':96,'xxhdpi':144,'xxxhdpi':192}[p.parent.name.split('-')[1]]
 im.resize((size,size),Image.Resampling.LANCZOS).save(p)
ios=Path('ios/Runner/Assets.xcassets/AppIcon.appiconset')
for img in json.loads((ios/'Contents.json').read_text())['images']:
 if 'filename' not in img:continue
 size=round(float(img['size'].split('x')[0])*float(img['scale'][:-1]))
 im.resize((size,size),Image.Resampling.LANCZOS).save(ios/img['filename'])
