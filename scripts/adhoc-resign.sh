# Sourced by build-installer.sh and build-local.sh.

# Re-sign any embedded frameworks ad-hoc, then the app itself, keeping the
# entitlements Xcode embedded, and verify the result. The app has no embedded
# frameworks today, so the loop does nothing until one is added.
adhoc_resign() {
    local app="$1"
    local fw
    for fw in "$app/Contents/Frameworks"/*.framework; do
        if [ -d "$fw" ]; then
            codesign --force --sign - "$fw" || return 1
        fi
    done

    codesign --force --sign - --preserve-metadata=entitlements,identifier "$app" || return 1
    codesign --verify --deep --strict "$app" || return 1
}
