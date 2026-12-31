#!/bin/bash

# build-installer.sh - Build and create a DMG installer for MLXServerManager
#
# Signing modes:
#   * Default (no MLXSM_DEVELOPER_ID / MLXSM_TEAM_ID set, or --adhoc):
#     ad-hoc signed, not notarized. No Apple account needed.
#   * Developer ID (both env vars set): signed with your Developer ID and,
#     unless --bypass-notary is given, notarized.

set -e  # Exit on error

# adhoc_resign
source "$(dirname "${BASH_SOURCE[0]}")/adhoc-resign.sh"

# Configuration
APP_NAME="MLXServerManager"
SCHEME="MLXServerManager"
CONFIGURATION="Release"
PROJECT="MLXServerManager.xcodeproj"
NOTARY_PROFILE="MLXServerManager"

DERIVED_DATA="build/DerivedData"  # kept between runs

# DMG window appearance. Sizes are in points; the background is rendered at 1x
# and 2x. DMG_BG_BLUR is a percentage of a 30 pt Gaussian blur.
DMG_BG_IMAGE="screenshots/main-dashboard-v2.2.png"
DMG_BG_BLUR=15
DMG_WINDOW_W=600
DMG_WINDOW_H=600
DMG_ICON_SIZE=128
DMG_ICON_Y=260
DMG_APP_X=150
DMG_LINK_X=450

# Read from environment variables
TEAM_ID="${MLXSM_TEAM_ID:-}"
DEVELOPER_ID="${MLXSM_DEVELOPER_ID:-}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Logging functions
log() { echo -e "✅ $1"; }
error() { echo -e "❌ $1" >&2; }
warning() { echo -e "⚠️  $1"; }
info() { echo -e "ℹ️  $1"; }

# Check required tools
check_requirements() {
    local missing_tools=()

    # Check for Xcode
    if ! command -v xcodebuild >/dev/null 2>&1; then
        missing_tools+=("xcodebuild (Install Xcode from App Store)")
    fi

    # Check for git
    if ! command -v git >/dev/null 2>&1; then
        missing_tools+=("git (Install Xcode Command Line Tools)")
    fi

    # Check for codesign
    if ! command -v codesign >/dev/null 2>&1; then
        missing_tools+=("codesign (Install Xcode Command Line Tools)")
    fi

    # Check for notarytool (if not bypassing)
    if [ "$BYPASS_NOTARY" = false ] && ! command -v xcrun >/dev/null 2>&1; then
        missing_tools+=("xcrun (Install Xcode Command Line Tools)")
    fi

    # Check optional tools
    if ! command -v xcpretty >/dev/null 2>&1; then
        warning "xcpretty not found - install with: gem install xcpretty"
        warning "Build output will be verbose without xcpretty"
    fi

    if ! command -v create-dmg >/dev/null 2>&1; then
        warning "create-dmg not found - install with: brew install create-dmg"
        warning "Using fallback DMG creation method"
    fi

    # Exit if required tools are missing
    if [ ${#missing_tools[@]} -gt 0 ]; then
        error "Missing required tools:"
        for tool in "${missing_tools[@]}"; do
            error "  - $tool"
        done
        echo ""
        error "Please install the missing tools and try again."
        exit 1
    fi

    # Auto-detect project directory
    if [ -e "$PROJECT" ]; then
        # Already in project root (-e checks if exists, whether file or directory)
        PROJECT_ROOT="."
    elif [ -e "../$PROJECT" ]; then
        # In Scripts directory
        PROJECT_ROOT=".."
        cd "$PROJECT_ROOT"
        log "Changed to project root directory"
    else
        error "Cannot find $PROJECT"
        error "Please run this script from the project root or Scripts directory"
        exit 1
    fi
}

# Progress animation
show_progress() {
    local pid=$1
    tput civis  # Hide cursor
    while kill -0 $pid 2>/dev/null; do
        for dots in "" "." ".." "..."; do
            printf "\r   Building%-4s " "$dots"
            sleep 0.1
            kill -0 $pid 2>/dev/null || break
        done
    done
    printf "\r                    \r"
    tput cnorm  # Show cursor
}

# Run xcodebuild with standard parameters
run_build() {
    local action="$1"
    local log_file="$2"
    local arch="$3"
    shift 3

    # Configure signing: Developer ID if configured, otherwise ad-hoc
    local sign_config=""
    if [ -n "$DEVELOPER_ID" ] && [ "$DEVELOPER_ID" != "-" ]; then
        # Use Developer ID (paid account)
        sign_config="DEVELOPMENT_TEAM='$TEAM_ID' CODE_SIGN_IDENTITY='$DEVELOPER_ID' CODE_SIGNING_REQUIRED=YES CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS='--timestamp --options=runtime'"
    else
        # Ad-hoc signing: no Apple account, no hardened runtime (library validation
        # would reject the embedded frameworks, which carry no shared Team ID)
        sign_config="DEVELOPMENT_TEAM='' CODE_SIGN_IDENTITY='-' CODE_SIGNING_REQUIRED=YES CODE_SIGNING_ALLOWED=YES CODE_SIGN_STYLE=Manual ENABLE_HARDENED_RUNTIME=NO OTHER_CODE_SIGN_FLAGS=''"
    fi

    local cmd="xcodebuild $action \
        -project '$PROJECT' \
        -scheme '$SCHEME' \
        -configuration '$CONFIGURATION' \
        $sign_config \
        ARCHS='$arch' \
        ONLY_ACTIVE_ARCH=NO \
        $*"

    if [ "$VERBOSE" = false ]; then
        cmd="$cmd -quiet"
        if command -v xcpretty >/dev/null 2>&1; then
            (eval "$cmd" 2>&1 | tee "$log_file" | xcpretty --no-utf --simple >/dev/null 2>&1) &
            local pid=$!
            show_progress $pid
            wait $pid
            return $?
        fi
    fi

    eval "$cmd" 2>&1 | tee "$log_file"
    return ${PIPESTATUS[0]}
}

# Notarize function (app or dmg)
notarize() {
    local file="$1"
    local type="$2"

    info "Notarizing $type (this may take 5-15 minutes)..."

    # Create zip if it's an app
    if [[ "$file" == *.app ]]; then
        local zip_path="${file}.zip"
        ditto -c -k --keepParent "$file" "$zip_path"
        file="$zip_path"
    fi

    # Submit for notarization
    if xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait; then
        log "$type notarization completed"

        # Staple the ticket (use original path for .app)
        local staple_target="${1}"
        xcrun stapler staple "$staple_target"

        # Clean up zip if created
        [[ "$file" == *.zip ]] && rm -f "$file"
        return 0
    else
        error "$type notarization failed!"
        [[ "$file" == *.zip ]] && rm -f "$file"
        return 1
    fi
}

# Render the DMG window background (blurred screenshot, glass panel, arrow and
# instructions) as a HiDPI TIFF. Uses the Swift toolchain that ships with Xcode.
make_dmg_background() {
    local out="$1"
    local app_name="$2"
    local work
    work="$(dirname "$out")"

    if [ ! -f "$DMG_BG_IMAGE" ]; then
        warning "$DMG_BG_IMAGE not found"
        return 1
    fi


    xcrun swift scripts/dmg-background.swift "$DMG_BG_IMAGE" "$work" "$app_name" \
        "$DMG_BG_BLUR" "$DMG_WINDOW_W" "$DMG_WINDOW_H" "$DMG_ICON_Y" \
        "$DMG_APP_X" "$DMG_LINK_X" || return 1
    tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" \
        -out "$out" >/dev/null || return 1
}

# Create DMG for specific architecture
create_installer() {
    local arch="$1"
    local suffix="$2"
    local display_name="$3"

    log "Building $display_name version..."

    local archive_path="$BUILD_DIR/$DMG_NAME-$suffix.xcarchive"
    local export_path="$BUILD_DIR/export-$suffix"
    local dmg_path="$BUILD_DIR/${DMG_NAME}-${DMG_VERSION}-$suffix.dmg"
    local error_log="$BUILD_DIR/build-$suffix.log"

    # Step 1: Archive
    info "Archiving for $display_name..."
    run_build archive "$error_log" "$arch" \
        -archivePath "$archive_path" \
        -derivedDataPath "$DERIVED_DATA" \
        -destination "platform=macOS" \
        MARKETING_VERSION="$APP_VERSION" \
        CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

    if [ ! -d "$archive_path" ]; then
        error "Archive failed for $display_name! Check $error_log for details"
        grep -E "(error:|ERROR:|failed|FAILED)" "$error_log" 2>/dev/null | tail -10
        return 1
    fi

    # Step 2: Export based on signing method
    info "Exporting app..."
    mkdir -p "$export_path"

    if [ -n "$DEVELOPER_ID" ] && [ "$DEVELOPER_ID" != "-" ]; then
        # Export with Developer ID
        cat > "$BUILD_DIR/exportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
</dict>
</plist>
EOF

        xcodebuild -exportArchive \
            -archivePath "$archive_path" \
            -exportPath "$export_path" \
            -exportOptionsPlist "$BUILD_DIR/exportOptions.plist" &>/dev/null
    else
        # Ad-hoc: no export profile needed, take the app straight from the archive
        cp -R "$archive_path/Products/Applications/$APP_BUNDLE_NAME.app" "$export_path/" \
            && adhoc_resign "$export_path/$APP_BUNDLE_NAME.app" \
            || { error "Ad-hoc signing failed"; return 1; }
    fi

    [ -d "$export_path/$APP_BUNDLE_NAME.app" ] || { error "Export failed"; return 1; }

    # Step 3: Notarize app (skip if bypassing)
    if [ "$BYPASS_NOTARY" = false ]; then
        notarize "$export_path/$APP_BUNDLE_NAME.app" "app" || return 1
    else
        warning "Skipping app notarization (signed but not notarized)"
    fi

    # Step 4: Create DMG
    info "Creating DMG for $display_name..."
    # Both methods package a folder that holds only the app
    local dmg_dir="$BUILD_DIR/dmg-$suffix"
    mkdir -p "$dmg_dir"
    cp -R "$export_path/$APP_BUNDLE_NAME.app" "$dmg_dir/"

    if command -v create-dmg >/dev/null 2>&1; then
        # A failed background only costs the looks, not the build
        local bg_dir="$BUILD_DIR/dmg-background-$suffix"
        local bg_args=()
        mkdir -p "$bg_dir"
        if make_dmg_background "$bg_dir/background.tiff" "$APP_BUNDLE_NAME"; then
            bg_args=(--background "$bg_dir/background.tiff")
        else
            warning "Could not render the DMG background - using a plain window"
        fi

        # Homebrew's create-dmg: options, then output DMG, then source folder
        create-dmg \
            --volname "$APP_BUNDLE_NAME $DMG_VERSION" \
            "${bg_args[@]}" \
            --window-pos 200 120 \
            --window-size "$DMG_WINDOW_W" "$DMG_WINDOW_H" \
            --icon-size "$DMG_ICON_SIZE" \
            --text-size 16 \
            --icon "$APP_BUNDLE_NAME.app" "$DMG_APP_X" "$DMG_ICON_Y" \
            --hide-extension "$APP_BUNDLE_NAME.app" \
            --app-drop-link "$DMG_LINK_X" "$DMG_ICON_Y" \
            "$dmg_path" "$dmg_dir" || { error "create-dmg failed"; return 1; }
        rm -rf "$bg_dir"
    else
        # Fallback to hdiutil
        ln -s /Applications "$dmg_dir/Applications"
        hdiutil create -volname "$APP_BUNDLE_NAME $DMG_VERSION" \
            -srcfolder "$dmg_dir" -ov -format UDZO "$dmg_path"
    fi
    rm -rf "$dmg_dir"

    [ -f "$dmg_path" ] || { error "DMG creation failed!"; return 1; }

    # Step 5: Sign DMG if we have Developer ID
    if [ -n "$DEVELOPER_ID" ] && [ "$DEVELOPER_ID" != "-" ]; then
        info "Signing DMG..."
        codesign --force --sign "$DEVELOPER_ID" "$dmg_path"

        if [ "$BYPASS_NOTARY" = false ]; then
            notarize "$dmg_path" "DMG" || return 1
        else
            warning "Skipping DMG notarization (signed but not notarized)"
        fi
    else
        info "DMG left unsigned (ad-hoc build)"
    fi

    # Generate checksum
    cd "$BUILD_DIR" && shasum -a 256 "$(basename "$dmg_path")" > "$(basename "$dmg_path").sha256" && cd - >/dev/null

    # Cleanup
    rm -rf "$archive_path" "$export_path" "$error_log" "$BUILD_DIR/exportOptions.plist"

    log "$display_name installer created: $dmg_path"
    return 0
}

# Print usage
print_usage() {
    echo "Usage: $0 [options]"
    echo "Options:"
    echo "  --version <version>  Version number, e.g. 61.0.0 (default: from the tag or project)"
    echo "  --build <number>    Build number (default: from the project)"
    echo "  --verbose           Show full build output"
    echo "  --adhoc             Ad-hoc sign, no notarization (default without a Developer ID)"
    echo "  --bypass-notary     Skip notarization (still signs with Developer ID)"
    echo "  --help              Show this help message"
}

# Print bypass instructions
print_bypass_instructions() {
    if [ -n "$DEVELOPER_ID" ] && [ "$DEVELOPER_ID" != "-" ]; then
        # Instructions for Developer ID signed but not notarized
        echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
        echo -e "${YELLOW}⚠️  Signed but Not Notarized - Testing Build${NC}"
        echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"

        echo -e "This build is signed with your Developer ID but not notarized."
        echo -e "Users will see an 'unidentified developer' warning.\n"

        echo -e "${GREEN}To install:${NC}"
        echo -e "  1. Right-click the DMG → Open"
        echo -e "  2. Click 'Open' in the warning dialog"
        echo -e "  3. Drag MLXServerManager to Applications"
        echo -e "  4. Right-click MLXServerManager.app → Open"
        echo -e "  5. Click 'Open' in the warning dialog\n"
    else
        # Instructions for ad-hoc signed builds
        echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
        echo -e "${YELLOW}⚠️  Ad-hoc signed, not notarized${NC}"
        echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"

        echo -e "macOS blocks the first launch of a downloaded copy."
        echo -e "${GREEN}To install:${NC}"
        echo -e "  1. Open the DMG and drag MLXServerManager to Applications"
        echo -e "  2. Open MLXServerManager; when macOS blocks it, go to System Settings → Privacy & Security"
        echo -e "  3. Click 'Open Anyway'"
        echo -e "  Or, in Terminal: xattr -dr com.apple.quarantine /Applications/$APP_BUNDLE_NAME.app\n"
        return
    fi

    echo -e "${YELLOW}Note:${NC} This build is for testing only, not for distribution to end users.\n"
}

# Parse arguments
VERSION=""
BUILD_NUMBER=""
VERBOSE=false
BYPASS_NOTARY=false
ADHOC=false

while [[ $# -gt 0 ]]; do
    case $1 in
        --version) VERSION="$2"; shift 2 ;;
        --build) BUILD_NUMBER="$2"; shift 2 ;;
        --universal|--intel-only|--arm-only|--separate)
            error "$1 is no longer supported: MLXServerManager ships for Apple Silicon only"; exit 1 ;;
        --adhoc) ADHOC=true; shift ;;
        --bypass-notary) BYPASS_NOTARY=true; shift ;;
        --help) print_usage; exit 0 ;;
        *) error "Unknown option: $1"; exit 1 ;;
    esac
done

APP_BUNDLE_NAME="$APP_NAME"
DMG_NAME="$APP_NAME"

# Without a Developer ID (or with --adhoc) build ad-hoc signed and skip notarization
if [ "$ADHOC" = true ] || [ -z "$TEAM_ID" ] || [ -z "$DEVELOPER_ID" ]; then
    ADHOC=true
    BYPASS_NOTARY=true
    TEAM_ID=""
    DEVELOPER_ID=""
    info "No Developer ID in use - building ad-hoc signed (not notarized)"
elif [ "$BYPASS_NOTARY" = true ]; then
    info "Using Developer ID for signing (without notarization)"
fi

# Check for notarization credentials (skip if bypassing)
if [ "$BYPASS_NOTARY" = false ]; then
    if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" &>/dev/null; then
        error "Notarization credentials not found!"
        error "Please run: xcrun notarytool store-credentials '$NOTARY_PROFILE'"
        error "  --apple-id 'your-apple-id@email.com'"
        error "  --team-id '$TEAM_ID'"
        error "  --password 'your-app-specific-password'"
        exit 1
    fi
elif [ "$ADHOC" = false ]; then
    warning "Bypassing notarization - app will be signed but not notarized"
fi

# Check requirements
check_requirements

# Detect version if not specified
if [ -z "$VERSION" ]; then
    # Get the last tag
    LAST_TAG=$(git describe --tags --abbrev=0 2>/dev/null || echo "")

    if [ -n "$LAST_TAG" ]; then
        # Check if HEAD is at the tag
        TAG_COMMIT=$(git rev-list -n 1 "$LAST_TAG" 2>/dev/null)
        HEAD_COMMIT=$(git rev-parse HEAD 2>/dev/null)

        if [ "$TAG_COMMIT" = "$HEAD_COMMIT" ]; then
            # No commits since tag, use tag version
            VERSION="${LAST_TAG#v}"  # Remove 'v' prefix if present
            log "At tag $LAST_TAG, using version: $VERSION"
        else
            # Commits exist after tag, use dev version
            SHORT_SHA=$(git rev-parse --short=8 HEAD)
            VERSION="dev-${SHORT_SHA}"
            log "Commits found after $LAST_TAG, using development version: $VERSION"
        fi
    else
        # No tags found, use dev version
        SHORT_SHA=$(git rev-parse --short=8 HEAD 2>/dev/null || echo "unknown")
        VERSION="dev-${SHORT_SHA}"
        log "No tags found, using development version: $VERSION"
    fi
fi

# Read an app setting from the project (the test target comes later in the file)
project_setting() {
    sed -nE "s/^[[:space:]]*$1 = ([^;]+);.*/\\1/p" "$PROJECT/project.pbxproj" | head -n 1
}

# A dev-<sha> version only names the DMG; the app keeps the project's version
DMG_VERSION="$VERSION"
APP_VERSION="$VERSION"
[[ "$VERSION" == dev-* ]] && APP_VERSION=$(project_setting MARKETING_VERSION)

BUILD_NUMBER="${BUILD_NUMBER:-$(project_setting CURRENT_PROJECT_VERSION)}"
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { error "--build needs a number"; exit 1; }
log "Using build number: $BUILD_NUMBER"

# Setup paths
BUILD_DIR="build"

# Prepare build directory
log "Building $APP_BUNDLE_NAME version $VERSION (Build $BUILD_NUMBER)"
mkdir -p "$BUILD_DIR"
find "$BUILD_DIR" -mindepth 1 -maxdepth 1 ! -name DerivedData -exec rm -rf {} +

create_installer "arm64" "AppleSilicon" "Apple Silicon"

# Summary
echo -e "\n${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${GREEN}✅ Build completed successfully!${NC}"
echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"

# List all created DMGs
for dmg in "$BUILD_DIR"/*.dmg; do
    if [ -f "$dmg" ]; then
        echo -e "📦 $(basename "$dmg")"
        echo -e "   📱 Version: ${GREEN}$VERSION${NC} (Build ${GREEN}$BUILD_NUMBER${NC})"
        echo -e "   📏 Size: ${GREEN}$(du -h "$dmg" | cut -f1)${NC}"
        echo -e "   📋 SHA256: ${GREEN}$(cat "$dmg.sha256" | awk '{print $1}')${NC}"
        # The warning for other builds comes with the instructions below
        [ "$BYPASS_NOTARY" = false ] && echo -e "   ✅ Notarized and ready for distribution"
        echo ""
    fi
done

# Show bypass instructions if applicable
[ "$BYPASS_NOTARY" = true ] && print_bypass_instructions

# GitHub Actions outputs (for the first DMG found)
if [ -n "$GITHUB_ACTIONS" ]; then
    for dmg in "$BUILD_DIR"/*.dmg; do
        if [ -f "$dmg" ]; then
            {
                echo "dmg-path=$dmg"
                echo "dmg-name=$(basename "$dmg")"
                echo "version=$VERSION"
                echo "sha256=$(cat "$dmg.sha256" | awk '{print $1}')"
            } >> "$GITHUB_OUTPUT"
            break
        fi
    done
fi

log "Done!"
