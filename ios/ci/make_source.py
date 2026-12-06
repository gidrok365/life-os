"""Источник SideStore/AltStore (source.json): позволяет установить LIFE OS и получать обновления прямо на iPhone."""
import json, os, sys, datetime

ipa_dir, out, build = sys.argv[1], sys.argv[2], sys.argv[3]
repo = os.environ.get("GITHUB_REPOSITORY", "gidrok365/life-os")
base = f"https://github.com/{repo}/releases/download/ios-latest"
ipa = "LIFE-OS-ios.ipa"
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
source = {
    "name": "LIFE OS",
    "identifier": "com.lifeos.personal.source",
    "subtitle": "Планировщик дня и дневник, всё на iPhone",
    "apps": [{
        "name": "LIFE OS",
        "bundleIdentifier": "com.lifeos.personal",
        "developerName": "LIFE OS",
        "subtitle": "День на одном циферблате",
        "localizedDescription": "Утренний опрос, адаптивный план с закреплённым временем, дневник, аналитика, восстановление, ассистент. Данные хранятся только на iPhone в зашифрованном виде.",
        "iconURL": f"{base}/icon.png",
        "tintColor": "79E5AE",
        "category": "lifestyle",
        "versions": [{
            "version": "1.0.0",
            "buildVersion": build,
            "date": now,
            "localizedDescription": f"Сборка {build}",
            "downloadURL": f"{base}/{ipa}",
            "size": os.path.getsize(os.path.join(ipa_dir, ipa)),
            "minOSVersion": "17.0",
        }],
        "appPermissions": {
            "entitlements": ["com.apple.developer.healthkit"],
            "privacy": {
                "NSMicrophoneUsageDescription": "Голосовой ввод",
                "NSSpeechRecognitionUsageDescription": "Распознавание речи на устройстве",
                "NSCameraUsageDescription": "Фото в дневник",
                "NSPhotoLibraryUsageDescription": "Фото в дневник",
                "NSFaceIDUsageDescription": "Блокировка приложения",
                "NSHealthShareUsageDescription": "Чтение данных Apple Health",
            },
        },
    }],
    "news": [],
}
json.dump(source, open(out, "w"), ensure_ascii=False, indent=2)
print(f"source.json: build {build}")
