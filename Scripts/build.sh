#!/bin/bash
set -euo pipefail

project_dir=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$project_dir"
mkdir -p .build 交付
stage=$(mktemp -d "$project_dir/.build/build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

app="$stage/本机额度面板.app"
appex="$app/Contents/PlugIns/LocalQuotaWidget.appex"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources/浏览器扩展" "$appex/Contents/MacOS" "$stage/浏览器扩展"

arch=$(/usr/bin/uname -m)
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
sdk_ver=$(/usr/bin/xcrun --sdk macosx --show-sdk-version)
swift_flags=(
    -swift-version 5
    -target "${arch}-apple-macosx14.0"
    -sdk "$sdk"
    -O
    -parse-as-library
    -module-cache-path "$project_dir/.build/module-cache"
)

echo "1/6 编译主应用 LocalQuotaPanel（${arch}, macOS SDK ${sdk_ver}）…"
/usr/bin/xcrun swiftc "${swift_flags[@]}" \
    Sources/QuotaReading.swift \
    Sources/QuotaRingViews.swift \
    Sources/PanelModel.swift \
    Sources/PanelView.swift \
    Sources/App.swift \
    -framework WidgetKit -framework SwiftUI -framework AppKit -framework ServiceManagement -framework Security -framework UserNotifications \
    -o "$app/Contents/MacOS/LocalQuotaPanel"

echo "2/6 编译 Chrome 桥接程序 LocalQuotaBridge…"
/usr/bin/xcrun swiftc "${swift_flags[@]}" \
    Sources/QuotaReading.swift \
    Sources/Bridge.swift \
    -o "$app/Contents/Helpers/LocalQuotaBridge"

echo "3/6 编译 macOS WidgetKit 桌面小组件 LocalQuotaWidget.appex…"
/usr/bin/xcrun swiftc "${swift_flags[@]}" \
    -application-extension \
    -Xlinker -e -Xlinker _NSExtensionMain \
    Sources/QuotaReading.swift \
    Sources/QuotaRingViews.swift \
    Sources/Widget/LocalQuotaWidget.swift \
    -framework WidgetKit -framework SwiftUI -framework AppKit \
    -o "$appex/Contents/MacOS/LocalQuotaWidget"

echo "4/6 生成应用图标与打包资源…"
iconset="$stage/AppIcon.iconset"
mkdir -p "$iconset"
/usr/bin/xcrun swift Scripts/make_icon.swift "$stage/icon-1024.png"
for sz in 16 32 128 256 512; do
    double=$((sz * 2))
    /usr/bin/sips -z "$sz" "$sz" "$stage/icon-1024.png" --out "$iconset/icon_${sz}x${sz}.png" >/dev/null
    /usr/bin/sips -z "$double" "$double" "$stage/icon-1024.png" --out "$iconset/icon_${sz}x${sz}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

/bin/cp Collectors/collect.py "$app/Contents/Resources/collect.py"
/bin/cp Sources/AppInfo.plist "$app/Contents/Info.plist"
/bin/cp Sources/Widget/WidgetInfo.plist "$appex/Contents/Info.plist"

# Stamp the current host macOS SDK version dynamically so the bundle works across macOS 14/15/26/27+.
/usr/libexec/PlistBuddy -c "Set :DTPlatformVersion ${sdk_ver}" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :DTSDKName macosx${sdk_ver}" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :DTPlatformVersion ${sdk_ver}" "$appex/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :DTSDKName macosx${sdk_ver}" "$appex/Contents/Info.plist"

for file in Extension/manifest.json Extension/*.js Extension/*.html Extension/*.css; do
    [[ "$file" == *.test.js ]] && continue
    if [[ -f "$file" ]]; then
        /bin/cp "$file" "$stage/浏览器扩展/"
        /bin/cp "$file" "$app/Contents/Resources/浏览器扩展/"
    fi
done

/usr/bin/plutil -lint "$app/Contents/Info.plist" >/dev/null
/usr/bin/plutil -lint "$appex/Contents/Info.plist" >/dev/null

echo "5/6 代码签名（优先使用 SIGN_IDENTITY 或本机 Apple Development 证书，否则本地临时签名）…"
sign_id="${SIGN_IDENTITY:-}"
if [[ -z "$sign_id" ]]; then
    detected=$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null | /usr/bin/awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}' || true)
    sign_id="${detected:--}"
fi
echo "    使用签名身份: $sign_id"
if [[ "$sign_id" == "-" ]]; then
    unverified=$(/usr/bin/security find-identity -p codesigning 2>/dev/null | /usr/bin/awk -F'"' '/Apple Development/{print $2; exit}' || true)
    if [[ -n "$unverified" ]]; then
        echo "    [提示] 检测到证书 \"$unverified\" 但证书链未校验通过（通常缺少 Apple WWDR G3 中间证书）。"
        echo "    可运行: security add-certificates -k ~/Library/Keychains/login.keychain-db /Applications/Xcode.app/Contents/SharedFrameworks/DVTFoundation.framework/Versions/A/Resources/AppleWWDRCA-2030.cer"
    else
        echo "    [提示] 未检测到 Apple Development 证书，已使用临时签名（-）。若 macOS 桌面「编辑小组件」未列出本应用，请在 Xcode -> Settings -> Accounts 添加免费 Apple ID 并创建 Apple Development 证书后重跑本脚本。"
    fi
fi

/usr/bin/codesign --force --sign "$sign_id" "$app/Contents/Helpers/LocalQuotaBridge"
/usr/bin/codesign --force --sign "$sign_id" --entitlements Sources/Widget/Widget.entitlements "$appex"
/usr/bin/codesign --force --sign "$sign_id" "$app"
/usr/bin/codesign --verify --deep --strict "$app"

echo "6/6 输出交付产物并生成 Xcode 工程…"
for item in 本机额度面板.app 浏览器扩展; do
    if [[ -e "交付/$item" ]]; then /bin/mv "交付/$item" "$stage/previous-$item"; fi
    if ! /bin/mv "$stage/$item" "交付/$item"; then
        if [[ -e "$stage/previous-$item" ]]; then /bin/mv "$stage/previous-$item" "交付/$item"; fi
        exit 1
    fi
done

/usr/bin/python3 Scripts/gen_xcodeproj.py >/dev/null

if [[ "${1:-}" == "--install" ]]; then
    echo "正在安装到 /Applications/本机额度面板.app …"
    pkill -x LocalQuotaPanel 2>/dev/null || true
    pkill -x LocalQuotaWidget 2>/dev/null || true
    /bin/rm -rf "/Applications/本机额度面板.app"
    /bin/cp -R "交付/本机额度面板.app" "/Applications/本机额度面板.app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/本机额度面板.app"
    /usr/bin/pluginkit -a "/Applications/本机额度面板.app/Contents/PlugIns/LocalQuotaWidget.appex" || true
    "/Applications/本机额度面板.app/Contents/MacOS/LocalQuotaPanel" --register-chrome
    echo "已安装到 /Applications/本机额度面板.app"
fi

printf '%s\n' "$project_dir/交付/本机额度面板.app"
