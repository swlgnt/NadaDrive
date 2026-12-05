#!/bin/bash
# Build dan kemas NadaDrive beserta widget di macOS (Bash 3.2+).
set -euo pipefail
die() { printf 'Gagal: %s\n' "$*" >&2; exit 1; }
help_text() {
    cat <<'HELP'
Pemakaian: bash Sign-NadaDrive-IPA.sh [path/ke/NadaDrive.xcodeproj]
Jalankan dari folder proyek atau simpan skrip di sebelah NadaDrive.xcodeproj.
Default: buat IPA bertanda tangan lokal, tanpa akun atau input Team ID.
Untuk ekspor development dengan provisioning Xcode, set TEAM_ID secara opsional.
Opsional: NADA_BASE_ID untuk mengganti bundle ID dasar saat build.
Hasil: folder dist/NadaDrive.XXXXXX/NadaDrive.ipa di sebelah proyek.
Untuk pemasangan IPA lokal di iPhone, gunakan alur signing perangkat Anda.
Sinkronisasi otomatis menggunakan App Group. Tanpa grup, pilih widget per layanan.
HELP
}
case ${1:-} in -h|--help) help_text; exit 0 ;; esac
[[ $# -le 1 ]] || { help_text >&2; exit 2; }
script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
if [[ $# -eq 1 ]]; then
    project=$1
else
    project=''
    for candidate in "$PWD/NadaDrive.xcodeproj" "$PWD" "$script_dir/NadaDrive.xcodeproj" "$PWD/NadaDrive/NadaDrive.xcodeproj" "$script_dir/NadaDrive/NadaDrive.xcodeproj"; do
        if [[ ${candidate##*/} == NadaDrive.xcodeproj && -f "$candidate/project.pbxproj" ]]; then
            project=$candidate
            break
        fi
    done
fi
[[ -n $project && -f "$project/project.pbxproj" ]] || die "Proyek belum ditemukan. Berikan path ke NadaDrive.xcodeproj sebagai argumen."
project=$(cd "$project" && pwd -P)
root=$(dirname "$project")
[[ $(uname -s) == Darwin ]] || die "Jalankan pada Mac dengan Xcode 26 atau lebih baru."
version=$(xcodebuild -version) || die "Pilih instalasi Xcode lengkap di Xcode > Settings > Locations > Command Line Tools."
major=$(awk '/^Xcode / {split($2,a,"."); print a[1]; exit}' <<< "$version")
[[ $major =~ ^[0-9]+$ && $major -ge 26 ]] || die "Proyek memerlukan Xcode 26 atau lebih baru."

team=${TEAM_ID:-}
settings=(-project "$project" -scheme NadaDrive -configuration Release -destination 'generic/platform=iOS')
if [[ -n $team && ! $team =~ ^[A-Z0-9]{10}$ ]]; then
    die "TEAM_ID opsional harus 10 karakter. Hapus variabel itu untuk membuat IPA lokal."
fi
if [[ -n ${NADA_BASE_ID:-} ]]; then
    [[ $NADA_BASE_ID =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "NADA_BASE_ID harus berupa bundle identifier unik, misalnya id.namadomain.NadaDrive."
    settings+=("NADA_BASE_ID=$NADA_BASE_ID")
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/NadaDrive.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
run_build() {
    local log="$tmp/xcodebuild.log"
    if xcodebuild "$@" 2>&1 | tee "$log"; then
        return 0
    fi
    mkdir -p "$root/dist"
    local failure_dir
    failure_dir=$(mktemp -d "$root/dist/BuildError.XXXXXX")
    mv "$log" "$failure_dir/xcodebuild.log"
    printf '\nLog lengkap: %s/xcodebuild.log\n' "$failure_dir" >&2
    LC_ALL=C awk '/(^|[[:space:]])(fatal )?error:/ { print; if (++n == 5) exit }' "$failure_dir/xcodebuild.log" >&2
    return 1
}
publish_ipa() {
    mkdir -p "$root/dist"
    local result
    result=$(mktemp -d "$root/dist/NadaDrive.XXXXXX")
    mv "$1" "$result/NadaDrive.ipa"
    printf '\nIPA tersimpan: %s/NadaDrive.ipa\n' "$result"
}

if [[ -z $team ]]; then
    printf '[1/3] Build untuk iPhone tanpa Team ID…\n'
    run_build "${settings[@]}" -derivedDataPath "$tmp/build" CODE_SIGNING_ALLOWED=NO build
    app="$tmp/package/Payload/NadaDrive.app"
    mkdir -p "$tmp/package/Payload"
    ditto "$tmp/build/Build/Products/Release-iphoneos/NadaDrive.app" "$app"
    widget="$app/PlugIns/NadaWidget.appex"
    [[ -d "$widget" ]] || die "Hasil build tidak memuat NadaWidget.appex."

    printf '[2/3] Menandatangani widget dan aplikasi secara lokal…\n'
    group=$(plutil -extract NadaAppGroup raw -o - "$app/Info.plist")
    widget_group=$(plutil -extract NadaAppGroup raw -o - "$widget/Info.plist")
    [[ $group =~ ^group[.][A-Za-z0-9.-]+$ && $widget_group == "$group" ]] || die "Konfigurasi App Group pada aplikasi dan widget tidak cocok."
    # App Group comes from the expanded Info.plist, including any bundle ID override.
    cat > "$tmp/local-entitlements.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>com.apple.security.application-groups</key><array><string>$group</string></array>
</dict></plist>
PLIST
    for bundle in "$widget" "$app"; do
        codesign --force --sign - --timestamp=none --generate-entitlement-der \
            --entitlements "$tmp/local-entitlements.plist" "$bundle"
        codesign --verify --strict "$bundle"
    done

    printf '[3/3] Mengemas Payload dan memeriksa isi IPA…\n'
    ditto -c -k --norsrc --keepParent "$tmp/package/Payload" "$tmp/NadaDrive.ipa"
    unzip -tq "$tmp/NadaDrive.ipa" >/dev/null
    unzip -Z1 "$tmp/NadaDrive.ipa" > "$tmp/entries"
    for entry in Payload/NadaDrive.app/Info.plist Payload/NadaDrive.app/PlugIns/NadaWidget.appex/Info.plist; do
        grep -Fxq "$entry" "$tmp/entries" || die "Komponen IPA tidak lengkap: $entry"
    done
    publish_ipa "$tmp/NadaDrive.ipa"
    printf '%s\n' "Saat memasang, sertakan NadaWidget.appex. Widget Now Playing dan Lyrics memakai $group bila tersedia; tanpa grup, data dikirim lewat pasteboard bernama."
    exit 0
fi

archive="$tmp/NadaDrive.xcarchive"
export_dir="$tmp/export"

printf '\n[1/3] Membuat archive dan menandatangani kedua target…\n'
if ! run_build "${settings[@]}" -archivePath "$archive" -allowProvisioningUpdates \
        "DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Automatic archive; then
    die "Archive gagal. Lihat error Xcode di atas. Untuk error signing, periksa akun Xcode, Team ID, bundle ID, dan App Group pada kedua target."
fi

cat > "$tmp/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>method</key><string>debugging</string>
  <key>destination</key><string>export</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$team</string>
</dict></plist>
PLIST
printf '\n[2/3] Mengekspor IPA pengembangan…\n'
if ! run_build -exportArchive -archivePath "$archive" \
        -exportOptionsPlist "$tmp/ExportOptions.plist" -exportPath "$export_dir" \
        -allowProvisioningUpdates; then
    die "Ekspor gagal. Periksa pesan Xcode di atas dan pastikan iPhone sudah terdaftar pada team."
fi

printf '\n[3/3] Memeriksa IPA, tanda tangan, dan App Group…\n'
shopt -s nullglob
ipas=("$export_dir"/*.ipa)
[[ ${#ipas[@]} -eq 1 ]] || die "Ekspor harus menghasilkan satu IPA."
ditto -x -k "${ipas[0]}" "$tmp/check"
app="$tmp/check/Payload/NadaDrive.app"
widget="$app/PlugIns/NadaWidget.appex"
[[ -d "$app" && -d "$widget" ]] || die "Aplikasi atau ekstensi NadaWidget tidak ditemukan dalam IPA."
group=$(plutil -extract NadaAppGroup raw -o - "$app/Info.plist")
[[ -n $group && $group == group.* ]] || die "Identitas App Group aplikasi tidak valid."
for bundle in "$widget" "$app"; do
    [[ -s "$bundle/embedded.mobileprovision" ]] || die "Profil provisioning hilang dari ${bundle##*/}."
    codesign --verify --strict --verbose=2 "$bundle" || die "Tanda tangan ${bundle##*/} tidak valid."
    codesign -d --entitlements - "$bundle" > "$tmp/signed.plist"
    # PlistBuddy treats dots in entitlement keys literally.
    members=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups' "$tmp/signed.plist")
    awk -v group="$group" '$1 == group && NF == 1 { found=1 } END { exit !found }' <<< "$members" || die "App Group $group tidak ada dalam tanda tangan ${bundle##*/}."
    bundle_group=$(plutil -extract NadaAppGroup raw -o - "$bundle/Info.plist")
    [[ $bundle_group == "$group" ]] || die "Konfigurasi App Group tidak cocok pada ${bundle##*/}."
done

publish_ipa "${ipas[0]}"
