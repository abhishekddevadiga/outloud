#!/bin/bash
# Builds Outloud.app.   ./build.sh            → build/Outloud.app
#                       ./build.sh --install  → also copies it to /Applications and opens it
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product Outloud
app=build/Outloud.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Outloud" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"

# macOS ties permissions to the signature. With a certificate they survive a rebuild; without one
# every rebuild looks like a new app. So if there's no certificate, make one for this Mac only.
# It stays in the login keychain ("Outloud Local Signing") and nothing is set to trust it.
name="Outloud Local Signing"
own_identity() { security find-identity -p codesigning | awk -v name="\"$name\"" 'index($0, name) && !found {print $2; found=1}'; }

make_identity() (
    set -e
    dir="$(mktemp -d)"
    trap 'rm -rf "$dir"' EXIT
    password="$(/usr/bin/openssl rand -hex 16)"
    cat > "$dir/config" <<END
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
END
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$dir/config" \
        -keyout "$dir/key" -out "$dir/cert" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$dir/key" -in "$dir/cert" -out "$dir/p12" -passout "pass:$password"
    security import "$dir/p12" -P "$password" -T /usr/bin/codesign >/dev/null
)

identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk 'NR==1 && /"/ {print $2}')}"
[[ -n "$identity" ]] || identity="$(own_identity)"
if [[ -z "$identity" ]]; then
    make_identity || true
    identity="$(own_identity)"
fi
if [[ -z "$identity" ]] || ! codesign --force --sign "$identity" "$app"; then
    echo "Signing without a certificate. Accessibility must be allowed again after each build."
    codesign --force --sign - "$app"
fi
echo "Built $app"

# What macOS uses to decide whether two builds are the same app.
requirement() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/.*designated => //p'; }

if [[ "${1:-}" == "--install" ]]; then
    target=/Applications/Outloud.app
    if [[ -e "$target" ]] && [[ "$(defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null)" != com.outloud.app ]]; then
        echo "$target is a different app. Not replacing it." >&2
        exit 1
    fi
    pkill -x Outloud && sleep 1 || true
    # Clear Outloud's old Accessibility entry, which no longer matches and would look "on" but not work.
    [[ "$(requirement "$target")" == "$(requirement "$app")" ]] || tccutil reset Accessibility com.outloud.app >/dev/null 2>&1 || true
    rm -rf "$target"
    cp -R "$app" "$target"
    open "$target"
    echo "Installed to $target"
fi
