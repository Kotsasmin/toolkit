#!/usr/bin/env bash
#
# Media downloader: YouTube videos and playlists with yt-dlp and ffmpeg.
# Created by Kotsasmin - https://kotsasmin.net
#
# Usage: media.sh [-o|--output DIR] [--from-toolkit]
#   Files are saved to ~/media unless -o DIR or the MEDIA_OUTPUT_DIR variable says otherwise.

SCRIPT_DIR="$(cd -P "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
UI_LIB="$SCRIPT_DIR/../lib/ui.sh"
if [ ! -f "$UI_LIB" ]; then
    echo "[✗] Missing $UI_LIB, run this from the full toolkit folder." >&2
    exit 1
fi
# shellcheck source=../lib/ui.sh
source "$UI_LIB"

FROM_TOOLKIT=false
output_dir="${MEDIA_OUTPUT_DIR:-$HOME/media}"
while [ $# -gt 0 ]; do
    case "$1" in
        --from-toolkit) FROM_TOOLKIT=true ;;
        -o|--output)
            [ -n "${2:-}" ] || { msg_err "$1 needs a folder"; exit 1; }
            output_dir="$2"
            shift
            ;;
        -h|--help)
            sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
    esac
    shift
done

if [ "$FROM_TOOLKIT" = "true" ]; then
    LEAVE_LABEL="Back to Main Menu"
else
    LEAVE_LABEL="Exit"
fi

# Wait for Enter before leaving when started from the toolkit menu, otherwise the menu
# clears the screen right away and the message is never seen.
fail() {
    msg_err "$*"
    [ "$FROM_TOOLKIT" = "true" ] && ui_pause "Press [Enter] to return to main menu..."
    exit 1
}

install_hint() {
    if command -v pacman &>/dev/null; then
        echo "sudo pacman -S $1"
    elif command -v apt-get &>/dev/null; then
        echo "sudo apt install $1"
    elif command -v dnf &>/dev/null; then
        echo "sudo dnf install $1"
    elif command -v zypper &>/dev/null; then
        echo "sudo zypper install $1"
    else
        echo "your package manager ($1)"
    fi
}

# run_root CMD...: runs a command as root (directly when already root, otherwise with sudo).
run_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v sudo &>/dev/null; then
        sudo "$@"
    else
        msg_err "Need root to install packages and 'sudo' is not available."
        return 1
    fi
}

# Debian/Ubuntu ship a yt-dlp that is often too old for YouTube, so there it comes
# from the official yt-dlp release instead (a single file in ~/.local/bin).
install_ytdlp_release() {
    local asset bin_dir="$HOME/.local/bin"
    case "$(uname -m)" in
        x86_64|amd64) asset="yt-dlp_linux" ;;
        aarch64|arm64) asset="yt-dlp_linux_aarch64" ;;
        armv7l|armv6l)
            command -v python3 &>/dev/null || { msg_err "python3 is needed for yt-dlp on 32-bit ARM."; return 1; }
            asset="yt-dlp"
            ;;
        *) msg_err "No yt-dlp release build for $(uname -m)."; return 1 ;;
    esac
    mkdir -p "$bin_dir" || return 1
    msg_info "Downloading the official yt-dlp release ($asset) to $bin_dir/yt-dlp..."
    if command -v curl &>/dev/null; then
        curl -fL --progress-bar -o "$bin_dir/yt-dlp.part" "https://github.com/yt-dlp/yt-dlp/releases/latest/download/$asset" || return 1
    elif command -v wget &>/dev/null; then
        wget -q --show-progress -O "$bin_dir/yt-dlp.part" "https://github.com/yt-dlp/yt-dlp/releases/latest/download/$asset" || return 1
    else
        msg_err "Need curl or wget to download yt-dlp."
        return 1
    fi
    chmod 755 "$bin_dir/yt-dlp.part" && mv -f "$bin_dir/yt-dlp.part" "$bin_dir/yt-dlp" || return 1
    case ":$PATH:" in
        *":$bin_dir:"*) ;;
        *)
            export PATH="$bin_dir:$PATH"
            msg_warn "$bin_dir is not in your PATH. Add it to your shell profile to run yt-dlp yourself."
            ;;
    esac
}

# install_deps yt-dlp ffmpeg...: installs the missing tools with the system's package manager.
install_deps() {
    local want=("$@") pkgs=()
    if command -v pacman &>/dev/null; then
        run_root pacman -S --needed --noconfirm "${want[@]}"
    elif command -v apt-get &>/dev/null; then
        [[ " ${want[*]} " == *" ffmpeg "* ]] && pkgs+=(ffmpeg)
        if [ ${#pkgs[@]} -gt 0 ]; then
            run_root apt-get update && run_root apt-get install -y "${pkgs[@]}" || return 1
        fi
        if [[ " ${want[*]} " == *" yt-dlp "* ]]; then
            install_ytdlp_release || return 1
        fi
    elif command -v dnf &>/dev/null; then
        # Fedora has ffmpeg-free in the main repos; full ffmpeg needs RPM Fusion
        for p in "${want[@]}"; do
            if [ "$p" = "ffmpeg" ] && ! dnf -q list --available ffmpeg &>/dev/null; then
                pkgs+=(ffmpeg-free)
            else
                pkgs+=("$p")
            fi
        done
        run_root dnf install -y "${pkgs[@]}"
    elif command -v zypper &>/dev/null; then
        run_root zypper --non-interactive install "${want[@]}"
    elif command -v apk &>/dev/null; then
        run_root apk add "${want[@]}"
    elif command -v brew &>/dev/null; then
        brew install "${want[@]}"
    else
        msg_err "No supported package manager found (pacman, apt, dnf, zypper, apk, brew)."
        return 1
    fi
}

find_missing() {
    missing=()
    command -v yt-dlp &>/dev/null || missing+=(yt-dlp)
    if ! command -v ffmpeg &>/dev/null || ! command -v ffprobe &>/dev/null; then
        missing+=(ffmpeg)
    fi
}

find_missing
if [ ${#missing[@]} -gt 0 ]; then
    msg_warn "The media downloader needs: ${missing[*]} (not found on this system)."
    if [ -t 0 ] && ui_confirm "Try to install ${missing[*]} automatically now?"; then
        install_deps "${missing[@]}"
        hash -r
        find_missing
        if [ ${#missing[@]} -eq 0 ]; then
            msg_ok "Installed. Starting the media downloader..."
            sleep 1
        fi
    fi
    if [ ${#missing[@]} -gt 0 ]; then
        fail "Missing ${missing[*]}. Install with: $(install_hint "${missing[*]}")"
    fi
fi

mkdir -p "$output_dir" || fail "Cannot create $output_dir"
output_dir="$(cd "$output_dir" && pwd)"

# Let yt-dlp pick the YouTube clients and user agent itself. Forcing the android/ios
# clients now only returns YouTube's 360p fallback stream, so "max quality" was 360p.
yt_args=(--restrict-filenames)
if [ -f "user_agent.txt" ]; then
    yt_args+=(--user-agent "$(xargs < user_agent.txt)")
fi
if [ -f "cookies.txt" ]; then
    yt_args+=(--cookies "cookies.txt")
fi

###############################################################################
# yt-dlp updates: YouTube changes often, an old yt-dlp is the most common reason
# downloads fail or get worse quality. The update uses whatever installed it.
###############################################################################

YTDLP_VERSION=""
YTDLP_LATEST=""

# Latest release tag from GitHub (the redirect of /releases/latest). Empty when offline.
ytdlp_latest() {
    command -v curl &>/dev/null || return 0
    curl -fsSI -m 5 https://github.com/yt-dlp/yt-dlp/releases/latest 2>/dev/null |
        tr -d '\r' | awk 'tolower($1)=="location:"{n=split($2,a,"/"); print a[n]}' | tail -n1
}

check_ytdlp() {
    YTDLP_VERSION=$(yt-dlp --version 2>/dev/null | head -n1)
    YTDLP_LATEST=$(ytdlp_latest)
}

# True when the installed version is older than the latest release (nightlies count as newer).
ytdlp_outdated() {
    [ -n "$YTDLP_LATEST" ] && [ -n "$YTDLP_VERSION" ] || return 1
    [ "$YTDLP_VERSION" = "$YTDLP_LATEST" ] && return 1
    [ "$(printf '%s\n%s\n' "$YTDLP_VERSION" "$YTDLP_LATEST" | sort -V | tail -n1)" = "$YTDLP_LATEST" ]
}

ytdlp_status() {
    if [ -z "$YTDLP_LATEST" ]; then
        echo "${YTDLP_VERSION:-unknown} ${DIM}(couldn't check for updates)${NC}"
    elif ytdlp_outdated; then
        echo "${YTDLP_VERSION} ${YELLOW}(update available: $YTDLP_LATEST)${NC}"
    else
        echo "${YTDLP_VERSION} ${GREEN}(latest)${NC}"
    fi
}

# Works out how yt-dlp was installed. Sets YTDLP_HOW and YTDLP_PKG.
ytdlp_install_method() {
    local path pkg
    YTDLP_HOW="release" YTDLP_PKG=""
    path=$(readlink -f "$(command -v yt-dlp)") || return
    YTDLP_PATH=$path
    if command -v pacman &>/dev/null && pkg=$(pacman -Qoq "$path" 2>/dev/null); then
        YTDLP_PKG=$pkg
        if pacman -Qmq 2>/dev/null | grep -qx "$pkg"; then YTDLP_HOW="aur"; else YTDLP_HOW="pacman"; fi
    elif command -v dpkg &>/dev/null && pkg=$(dpkg -S "$path" 2>/dev/null); then
        YTDLP_HOW="apt" YTDLP_PKG=${pkg%%:*}
    elif command -v rpm &>/dev/null && pkg=$(rpm -qf --qf '%{NAME}' "$path" 2>/dev/null); then
        YTDLP_PKG=$pkg
        if command -v dnf &>/dev/null; then YTDLP_HOW="dnf"; else YTDLP_HOW="zypper"; fi
    elif command -v apk &>/dev/null && apk info -W "$path" &>/dev/null; then
        YTDLP_HOW="apk" YTDLP_PKG=yt-dlp
    elif [[ $path == */Cellar/* || $path == */homebrew/* || $path == */linuxbrew/* ]]; then
        YTDLP_HOW="brew"
    elif [[ $path == */pipx/venvs/* ]]; then
        YTDLP_HOW="pipx"
    elif [[ $path == */site-packages/* || $path == */dist-packages/* ]] || head -c 64 "$path" 2>/dev/null | grep -q '^#!.*python'; then
        YTDLP_HOW="pip"
    fi
}

ytdlp_how_label() {
    case $YTDLP_HOW in
        pacman) echo "Arch package ($YTDLP_PKG)" ;;
        aur) echo "AUR package ($YTDLP_PKG)" ;;
        apt) echo "Debian/Ubuntu package ($YTDLP_PKG)" ;;
        dnf) echo "Fedora package ($YTDLP_PKG)" ;;
        zypper) echo "openSUSE package ($YTDLP_PKG)" ;;
        apk) echo "Alpine package" ;;
        brew) echo "Homebrew" ;;
        pipx) echo "pipx" ;;
        pip) echo "pip (Python)" ;;
        *) echo "official release file ($YTDLP_PATH)" ;;
    esac
}

update_ytdlp() {
    local helper="" cmd_desc
    echo ""
    msg_info "Checking for yt-dlp updates..."
    check_ytdlp
    ytdlp_install_method
    echo -e "  ${BOLD}Installed:${NC} $(ytdlp_status)"
    echo -e "  ${BOLD}Installed with:${NC} $(ytdlp_how_label)"
    if [ -z "$YTDLP_LATEST" ]; then
        msg_warn "Couldn't reach GitHub to check the latest version."
        ui_confirm "Try updating anyway?" || return 0
    elif ! ytdlp_outdated; then
        msg_ok "yt-dlp is already the latest version."
        return 0
    fi

    case $YTDLP_HOW in
        pacman)
            # Arch doesn't support updating one package on its own (partial upgrades can break the system)
            msg_warn "On Arch the safe way is a full system upgrade (sudo pacman -Syu): it updates every package, not just yt-dlp."
            msg_warn "The Arch package can also be a day or two behind the GitHub release."
            ui_confirm "Run a full system upgrade now?" || return 0
            run_root pacman -Syu
            ;;
        aur)
            for h in paru yay; do command -v "$h" &>/dev/null && { helper=$h; break; }; done
            if [ -z "$helper" ]; then
                msg_err "No AUR helper (paru/yay) found. Rebuild $YTDLP_PKG from the AUR yourself."
                return 1
            fi
            ui_confirm "Rebuild $YTDLP_PKG with $helper?" || return 0
            if [ "$(id -u)" -eq 0 ]; then
                msg_err "AUR helpers must not run as root. Run the media downloader as your normal user."
                return 1
            fi
            "$helper" -S "$YTDLP_PKG"
            ;;
        apt)
            ui_confirm "Update $YTDLP_PKG with apt (sudo apt-get install --only-upgrade)?" &&
                { run_root apt-get update && run_root apt-get install -y --only-upgrade "$YTDLP_PKG"; }
            check_ytdlp
            if ytdlp_outdated; then
                msg_warn "Debian/Ubuntu's yt-dlp is still $YTDLP_VERSION, older than $YTDLP_LATEST, and YouTube breaks old versions."
                msg_info "The official release can go in ~/.local/bin instead (your user only, the apt package stays)."
                if ui_confirm "Install the official yt-dlp release in ~/.local/bin?"; then
                    install_ytdlp_release || return 1
                    case ":$PATH:" in
                        *":$HOME/.local/bin:"*)
                            [ "$(command -v yt-dlp)" = "$HOME/.local/bin/yt-dlp" ] ||
                                msg_warn "$HOME/.local/bin comes after /usr/bin in your PATH, so the old apt yt-dlp still runs in your shell. This downloader uses the new one."
                            ;;
                    esac
                    export PATH="$HOME/.local/bin:$PATH"
                fi
            fi
            ;;
        dnf)
            ui_confirm "Update $YTDLP_PKG with dnf?" && run_root dnf upgrade -y "$YTDLP_PKG"
            ;;
        zypper)
            ui_confirm "Update $YTDLP_PKG with zypper?" && run_root zypper --non-interactive update "$YTDLP_PKG"
            ;;
        apk)
            ui_confirm "Update yt-dlp with apk?" && run_root apk upgrade yt-dlp
            ;;
        brew)
            ui_confirm "Update yt-dlp with Homebrew?" && brew upgrade yt-dlp
            ;;
        pipx)
            ui_confirm "Update yt-dlp with pipx?" && pipx upgrade yt-dlp
            ;;
        pip)
            msg_warn "Installed with pip. Some distros block pip outside a virtual env (PEP 668), then use pipx instead."
            ui_confirm "Update with: python3 -m pip install -U --user yt-dlp?" && python3 -m pip install -U --user "yt-dlp[default]"
            ;;
        *)
            cmd_desc="yt-dlp -U (its built-in updater)"
            if [ -w "$YTDLP_PATH" ]; then
                ui_confirm "Update with $cmd_desc?" && yt-dlp -U
            else
                ui_confirm "Update with $cmd_desc? It needs root for $YTDLP_PATH" && run_root "$YTDLP_PATH" -U
            fi
            ;;
    esac
    hash -r
    check_ytdlp
    echo ""
    echo -e "  ${BOLD}yt-dlp now:${NC} $(ytdlp_status)"
}

SINGLE_TEMPLATE="%(title)s-%(id)s.%(ext)s"
# Each playlist gets its own folder, numbered so the files stay in playlist order.
PLAYLIST_TEMPLATE="%(playlist_title)s/%(playlist_index)03d-%(title)s-%(id)s.%(ext)s"

# pick_scope URL ALLOW_PLAYLIST: sets SCOPE to "single" or "playlist".
pick_scope() {
    local url="$1" allow_playlist="$2" scope_choice
    SCOPE="single"
    [[ "$url" == *"list="* ]] || return 0

    local has_video=false
    [[ "$url" == *"v="* || "$url" == *"youtu.be/"* || "$url" == *"/shorts/"* ]] && has_video=true

    if [ "$allow_playlist" != "true" ]; then
        if [ "$has_video" = "true" ]; then
            msg_warn "This option takes one video, the rest of the playlist is skipped."
            return 0
        fi
        msg_err "This option needs a single video link, not a playlist."
        return 1
    fi

    if [ "$has_video" = "false" ]; then
        SCOPE="playlist"
        return 0
    fi

    echo ""
    msg_info "This link is a video inside a playlist."
    ui_option 1 "Just this video"
    ui_option 2 "The whole playlist" "YouTube Mixes can be hundreds of videos"
    ui_read_choice "Select [1-2]: " scope_choice || return 1
    [ "$scope_choice" = "2" ] && SCOPE="playlist"
    return 0
}

# scope_args: yt-dlp arguments for the chosen scope.
scope_args() {
    if [ "$SCOPE" = "playlist" ]; then
        echo "--yes-playlist"
        echo "-o"
        echo "$output_dir/$PLAYLIST_TEMPLATE"
    else
        echo "--no-playlist"
        echo "-o"
        echo "$output_dir/$SINGLE_TEMPLATE"
    fi
}

download_discord() {
    local url="$1" timestamp temp_file output_file duration
    timestamp=$(date +%s)
    temp_file="$output_dir/.temp_video_${timestamp}.mp4"
    output_file="$output_dir/discord_video_${timestamp}.mp4"

    yt-dlp "${yt_args[@]}" --no-playlist -S "res:480" -f "bv*+ba/b" \
        --merge-output-format mp4 --no-add-metadata -o "$temp_file" "$url" || return 1
    [ -f "$temp_file" ] || return 1

    duration=$(ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 "$temp_file")
    duration="${duration%.*}"
    if ! [[ "$duration" =~ ^[0-9]+$ ]] || [ "$duration" -lt 1 ]; then
        rm -f "$temp_file"
        msg_err "Could not determine video duration."
        return 1
    fi

    local target_size_bytes=9500000 audio_bitrate=64000 video_bitrate actual_size
    video_bitrate=$((target_size_bytes * 8 / duration - audio_bitrate))
    actual_size=$(wc -c < "$temp_file")

    if [ "$actual_size" -le "$target_size_bytes" ]; then
        msg_info "File is already under 10MB."
        mv "$temp_file" "$output_file"
    elif [ "$video_bitrate" -lt 50000 ]; then
        rm -f "$temp_file"
        msg_err "Video is too long to fit in 10MB at a watchable quality."
        return 1
    else
        msg_info "Compressing to <10MB (target video bitrate: $((video_bitrate / 1000))k)..."
        local passlog="$output_dir/.ffmpeg2pass_${timestamp}"
        ffmpeg -y -i "$temp_file" -c:v libx264 -preset slower -b:v "$video_bitrate" -pass 1 \
            -passlogfile "$passlog" -an -f mp4 /dev/null &&
        ffmpeg -i "$temp_file" -c:v libx264 -preset slower -b:v "$video_bitrate" -pass 2 \
            -passlogfile "$passlog" -c:a aac -b:a "$audio_bitrate" -map_metadata -1 "$output_file"
        local rc=$?
        rm -f "$temp_file" "$passlog"*
        [ $rc -eq 0 ] || return 1
    fi
    SAVED_TO="$output_file"
}

# download CHOICE: asks for a link and downloads it. Returns non-zero on failure.
download() {
    local choice="$1" url
    echo ""
    read -rp "Enter YouTube video or playlist URL: " url || return 1
    url="${url//[[:space:]]/}"
    if [ -z "$url" ]; then
        msg_err "No URL provided."
        return 1
    fi

    SAVED_TO="$output_dir"
    if [ "$choice" = "3" ]; then
        pick_scope "$url" false || return 1
        echo ""
        msg_info "Downloading video for Discord (<10MB)..."
        download_discord "$url" || { msg_err "Download failed (see the output above)."; return 1; }
        return 0
    fi

    pick_scope "$url" true || return 1
    local out_args=()
    mapfile -t out_args < <(scope_args)
    [ "$SCOPE" = "playlist" ] && SAVED_TO="$output_dir/<playlist name>"

    echo ""
    case "$choice" in
        1)
            msg_info "Downloading audio (MP3)..."
            yt-dlp "${yt_args[@]}" "${out_args[@]}" -x --audio-format mp3 --audio-quality 0 \
                --add-metadata --embed-thumbnail "$url"
            ;;
        2)
            msg_info "Downloading video (max quality)..."
            yt-dlp "${yt_args[@]}" "${out_args[@]}" -f "bv*+ba/b" \
                --merge-output-format mp4 --add-metadata --embed-thumbnail "$url"
            ;;
        4)
            msg_info "Downloading video (1080p max, H.264/MP4)..."
            # -S "res:1080" compares the smaller side, so vertical Shorts (1080x1920) count
            # as 1080p. A [height<=1080] filter would drop them to 608x1080.
            # H.264 needs more bits than VP9/AV1 for the same picture, so at the same
            # resolution this file can be bigger than the max-quality one.
            yt-dlp "${yt_args[@]}" "${out_args[@]}" \
                -S "res:1080,vcodec:h264,acodec:aac" \
                -f "bv*[vcodec^=avc1]+ba[acodec^=mp4a]/bv*[vcodec^=avc1]+ba/b[vcodec^=avc1]/bv*+ba/b" \
                --merge-output-format mp4 --add-metadata --embed-thumbnail "$url"
            ;;
    esac || { msg_err "Download failed (see the yt-dlp output above)."; return 1; }
}

check_ytdlp
while true; do
    ui_banner "Media Downloader"
    echo -e "  ${BOLD}Saves to:${NC} $output_dir"
    echo -e "  ${BOLD}Accepts:${NC}  YouTube videos and playlists"
    echo -e "  ${BOLD}yt-dlp:${NC}   $(ytdlp_status)"
    if ytdlp_outdated; then
        echo -e "  ${YELLOW}An old yt-dlp is the usual cause of failed or low-quality downloads, press 6 to update.${NC}"
    fi
    echo ""
    ui_title "Select download type:"
    ui_option 1 "Audio" "MP3, max quality, metadata"
    ui_option 2 "Video" "max quality, metadata"
    ui_option 3 "Video for Discord" "<10MB, no metadata, single video"
    ui_option 4 "Video FHD" "1080p max, H.264/MP4 compatible, no re-encoding"
    ui_option 5 "Open output folder"
    if ytdlp_outdated; then
        ui_option 6 "Update yt-dlp" "$YTDLP_VERSION -> $YTDLP_LATEST"
    else
        ui_option 6 "Update yt-dlp" "check and update"
    fi
    ui_back 0 "$LEAVE_LABEL"
    echo ""
    ui_read_choice "Select an option [0-6]: " choice || exit 0

    case "$choice" in
        0|q|Q|b|B)
            exit 0
            ;;
        1|2|3|4)
            if download "$choice"; then
                echo ""
                msg_ok "Done! Saved to $SAVED_TO"
                if ui_confirm "Open the output folder?"; then
                    open_target "$output_dir"
                fi
            fi
            ui_pause "Press [Enter] to return to the media menu..."
            ;;
        5)
            open_target "$output_dir"
            ui_pause "Press [Enter] to return to the media menu..."
            ;;
        6)
            update_ytdlp
            ui_pause "Press [Enter] to return to the media menu..."
            ;;
        *)
            ui_invalid "$choice"
            ;;
    esac
done
