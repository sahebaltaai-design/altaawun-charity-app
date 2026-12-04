from pathlib import Path
import plistlib
p=Path('android/app/src/main/AndroidManifest.xml')
if p.exists():
    s=p.read_text()
    for name in ('ACCESS_COARSE_LOCATION','ACCESS_FINE_LOCATION'):
        if 'android.permission.'+name not in s:
            s=s.replace('<application',f'<uses-permission android:name="android.permission.{name}" />\n    <application',1)
    for name in ('android.hardware.location', 'android.hardware.location.gps', 'android.hardware.location.network'):
        if name not in s:
            s=s.replace('<application',f'<uses-feature android:name="{name}" android:required="false" />\n    <application',1)
    p.write_text(s)
p=Path('ios/Runner/Info.plist')
if p.exists():
    d=plistlib.loads(p.read_bytes());d['NSLocationWhenInUseUsageDescription']='نستخدم موقعك عند طلبك لتعبئة عنوان التسجيل تلقائياً.';p.write_bytes(plistlib.dumps(d))
