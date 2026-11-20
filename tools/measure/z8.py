from PIL import Image
U=".appdata/Godot/app_userdata/\u6df1\u6d77\u9b54\u5854 DeepSea Tower"
S=8
def crop(path,cx,cy,box=48):
    im=Image.open(path).convert("RGB")
    c=im.crop((cx-box,cy-box,cx+box,cy+box))
    return c.resize((c.width*S,c.height*S), Image.NEAREST)
W=48*2*S
sheet=Image.new("RGB",(W*2+10, W),(20,20,20))
sheet.paste(crop("_an/a031.png",101,105),(0,0))
sheet.paste(crop(U+"/seq_02.png",1193,707),(W+10,0))
sheet.save("_z8.png")
print("_z8.png",sheet.size)
