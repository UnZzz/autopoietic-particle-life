import csv
import glob

def to_number(x):
    try:
        if "." in x:
            return float(x)
        return int(x)
    except:
        return x  # 如果真的不是数字，就保持原样

for filename in glob.glob("*.csv"):
    print(f"Processing {filename} ...")

    matrix = []
    with open(filename, newline='', encoding='utf-8') as f:
        reader = csv.reader(f)
        for row in reader:
            matrix.append([to_number(item.strip()) for item in row])

    flattened = [item for row in matrix for item in row]

    print("Flattened numeric array:")
    print(flattened)
    print()
