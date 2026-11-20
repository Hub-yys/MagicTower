from PIL import Image
U=".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
S=5
half=70   # 140x140 窗口
def crop(path,cx,cy,box=70):
    im=Image.open(path).convert("RGB")
    c=im.crop((cx-box,cy-box,cx+box,cy+box))
    return c.resize((c.width*S,c.height*S), Image.NEAREST)
W=half*2*S; H=W
sheet=Image.new("RGB",(W*5, H*2+8),(20,20,20))
for k in range(5):
    r=crop("_an/a%03d.png"%(29+k),101,105,half)
    o=crop(U+"/seq_%02d.png"%k,1193,707,half)
    sheet.paste(r,(k*W,0)); sheet.paste(o,(k*W,H+8))
sheet.save("_pair15.png")
print("_pair15.png",sheet.size)
