import os
import random
import sys

from PIL import Image, ImageDraw


def photo(width, height, seed):
    rng = random.Random(seed)
    base = Image.new("RGB", (8, 6))
    base.putdata([(rng.randrange(40, 230), rng.randrange(40, 230), rng.randrange(40, 230)) for _ in range(48)])
    image = base.resize((width, height), Image.BICUBIC)
    detail = Image.new("RGB", (width // 6, height // 6))
    detail.putdata([(rng.randrange(256), rng.randrange(256), rng.randrange(256)) for _ in range((width // 6) * (height // 6))])
    detail = detail.resize((width, height), Image.BILINEAR)
    return Image.blend(image, detail, 0.22)


def screenshot(width, height, seed):
    rng = random.Random(seed)
    image = Image.new("RGB", (width, height), (246, 246, 248))
    draw = ImageDraw.Draw(image)
    draw.rectangle((0, 0, width, 104), fill=(232, 232, 236))
    draw.rectangle((0, 104, width // 5, height), fill=(238, 238, 242))
    y = 160
    while y < height - 60:
        x = width // 5 + 60
        for _ in range(rng.randrange(4, 12)):
            w = rng.randrange(60, 260)
            draw.rectangle((x, y, x + w, y + 22), fill=(rng.randrange(30, 120),) * 3)
            x += w + 18
            if x > width - 200:
                break
        y += 52
    return image


def chart(width, height, seed):
    rng = random.Random(seed)
    image = Image.new("RGB", (width, height), (255, 255, 255))
    draw = ImageDraw.Draw(image)
    bars = 14
    step = (width - 160) // bars
    for index in range(bars):
        top = rng.randrange(120, height - 120)
        draw.rectangle((100 + index * step, top, 100 + index * step + step - 20, height - 80), fill=(217, 119, 87))
    draw.line((90, height - 80, width - 40, height - 80), fill=(60, 60, 70), width=4)
    return image


def main(folder):
    os.makedirs(folder, exist_ok=True)
    sizes = [(2048, 1536), (2048, 1536), (4032, 3024), (2048, 1536), (1536, 2048), (4032, 3024)]
    for index, (width, height) in enumerate(sizes, 1):
        photo(width, height, index).save(os.path.join(folder, f"photo-{index}.jpg"), quality=85)
    for index in range(1, 4):
        screenshot(2940, 1912, 100 + index).save(os.path.join(folder, f"shot-{index}.png"), optimize=True)
    for index in range(1, 3):
        chart(1600, 1000, 200 + index).save(os.path.join(folder, f"chart-{index}.png"), optimize=True)
    for name in sorted(os.listdir(folder)):
        print(name, os.path.getsize(os.path.join(folder, name)))


if __name__ == "__main__":
    main(sys.argv[1])
