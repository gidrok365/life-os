"""Извлекает скриншоты из .xcresult (xcresulttool export attachments) и раскладывает по папкам устройства."""
import json, os, shutil, subprocess, sys

def main(xcresult, out):
    tmp = out + "/_raw"
    os.makedirs(tmp, exist_ok=True)
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", xcresult, "--output-path", tmp], check=True)
    manifest = json.load(open(os.path.join(tmp, "manifest.json")))
    n = 0
    for test in manifest:
        for a in test.get("attachments", []):
            name = a.get("suggestedHumanReadableName", a["exportedFileName"])
            # имя вложения: <устройство>__<тема-размер-состояние>__<экран>_<...>.png
            base = name.split("_0_")[0] if "_0_" in name else os.path.splitext(name)[0]
            parts = base.split("__")
            if len(parts) < 3:
                continue
            dest = os.path.join(out, parts[0], parts[1])
            os.makedirs(dest, exist_ok=True)
            shutil.copy(os.path.join(tmp, a["exportedFileName"]), os.path.join(dest, parts[2] + ".png"))
            n += 1
    shutil.rmtree(tmp)
    print(f"screenshots: {n}")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
