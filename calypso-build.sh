#!/usr/bin/env bash
# ============================================================================
#   Calypso Linux - ISO build script
#   Arch-based | KDE Plasma | AUR ready | Calamares + calypsoinstall (TUI)
#
#   Run on an Arch Linux machine (or Arch VM/container) as a NORMAL user
#   with sudo access:
#
#       chmod +x calypso-build.sh
#       ./calypso-build.sh
#
#   Options:
#       --profile-only   only generate the archiso profile (no AUR, no ISO)
#       --skip-aur       reuse packages already in ./calypso-work/localrepo
#       -h, --help
# ============================================================================
set -euo pipefail

WORK="${WORK:-$PWD/calypso-work}"
OUT="${OUT:-$PWD/out}"
PROFILE="$WORK/profile"
LOCALREPO="$WORK/localrepo"
RELENG="${RELENG:-/usr/share/archiso/configs/releng}"
AUR_PKGS=(yay-bin calamares)

PROFILE_ONLY=0
SKIP_AUR=0
for arg in "$@"; do
  case "$arg" in
    --profile-only) PROFILE_ONLY=1 ;;
    --skip-aur)     SKIP_AUR=1 ;;
    -h|--help)      sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg"; exit 1 ;;
  esac
done

c_cyan=$'\e[36m'; c_blue=$'\e[34m'; c_off=$'\e[0m'
say() { echo "${c_cyan}==>${c_off} $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[[ $EUID -ne 0 ]] || die "Run as a normal user, not root (makepkg refuses to run as root)."

# ----------------------------------------------------------------------------
check_deps() {
  local missing=()
  for bin in mkarchiso makepkg git repo-add sudo; do
    command -v "$bin" >/dev/null || missing+=("$bin")
  done
  if ((${#missing[@]})); then
    die "Missing: ${missing[*]}  ->  sudo pacman -S --needed archiso base-devel git"
  fi
}

# ----------------------------------------------------------------------------
build_aur() {
  say "Building AUR packages into a local repo (${AUR_PKGS[*]})"
  mkdir -p "$LOCALREPO" "$WORK/aur"
  for pkg in "${AUR_PKGS[@]}"; do
    rm -rf "$WORK/aur/$pkg"
    git clone --depth 1 "https://aur.archlinux.org/$pkg.git" "$WORK/aur/$pkg"
    ( cd "$WORK/aur/$pkg" && makepkg -sf --noconfirm --needed )
    cp -f "$WORK/aur/$pkg"/*.pkg.tar.zst "$LOCALREPO/"
  done
  rm -f "$LOCALREPO"/calypso-local.db* "$LOCALREPO"/calypso-local.files*
  repo-add "$LOCALREPO/calypso-local.db.tar.gz" "$LOCALREPO"/*.pkg.tar.zst
}

# ----------------------------------------------------------------------------
make_profile() {
  say "Generating archiso profile"
  [[ -d "$RELENG" ]] || die "releng profile not found at $RELENG (install the archiso package)"
  rm -rf "$PROFILE"
  mkdir -p "$WORK"
  cp -r "$RELENG" "$PROFILE"
  local A="$PROFILE/airootfs"
  mkdir -p "$A"

  # ---- remove releng bits that conflict with a desktop distro ---------------
  find "$A/etc/systemd/system" \( -name 'iwd.service' -o -name 'systemd-networkd.service' \
       -o -name 'systemd-networkd-wait-online.service' -o -name 'sshd.service' \) -delete 2>/dev/null || true
  rm -f "$A/etc/ssh/sshd_config.d/10-archiso.conf"
  rm -rf "$A/etc/systemd/network" 2>/dev/null || true

  # ---- profiledef -----------------------------------------------------------
  sed -i 's|^iso_name=.*|iso_name="calypso"|;
          s|^iso_label=.*|iso_label="CALYPSO_$(date +%Y%m)"|;
          s|^iso_publisher=.*|iso_publisher="Calypso Linux"|;
          s|^iso_application=.*|iso_application="Calypso Live/Install Medium"|' "$PROFILE/profiledef.sh"
  sed -i '/^airootfs_image_type=/d;/^airootfs_image_tool_options=/d' "$PROFILE/profiledef.sh"
  cat >> "$PROFILE/profiledef.sh" <<'CALYPSO_EOF'

# --- Calypso additions ---
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '15' '-b' '1M')
file_permissions+=(
  ["/home/liveuser"]="1000:1000:750"
  ["/home/liveuser/Desktop/install-calypso.desktop"]="1000:1000:755"
  ["/etc/sudoers.d/10-liveuser"]="0:0:440"
  ["/etc/sudoers.d/10-wheel"]="0:0:440"
  ["/usr/local/bin/calypso-install"]="0:0:755"
  ["/usr/local/bin/calypsoinstall"]="0:0:755"
  ["/usr/local/bin/calp"]="0:0:755"
  ["/etc/grub.d/45_calypso_recovery"]="0:0:755"
  ["/home/liveuser/Desktop/install-calypso-terminal.desktop"]="1000:1000:755"
  ["/usr/local/bin/calypso-pre-initcpio"]="0:0:755"
  ["/usr/local/bin/calypso-post-install"]="0:0:755"
  ["/usr/local/bin/calypso-firstboot"]="0:0:755"
)
CALYPSO_EOF

  # ---- rebrand boot menus ---------------------------------------------------
  for d in syslinux efiboot grub; do
    [[ -d "$PROFILE/$d" ]] && grep -rl "Arch Linux" "$PROFILE/$d" 2>/dev/null | xargs -r sed -i 's/Arch Linux/Calypso/g'
  done

  # ---- packages -------------------------------------------------------------
  cat > "$PROFILE/packages.x86_64" <<'CALYPSO_EOF'
# ---- base system ----
base
linux
linux-headers
linux-firmware
sof-firmware
intel-ucode
amd-ucode
mkinitcpio
mkinitcpio-archiso
sudo
base-devel
git
nano
vim
bash-completion
man-db
man-pages
less
wget
curl
rsync
unzip
zip
p7zip
unrar
htop
btop
fastfetch
openssh
usbutils
pciutils
lshw
reflector
pacman-contrib
arch-install-scripts
terminus-font
dialog

# ---- snapshots / recovery ----
snapper
snap-pac
grub-btrfs
inotify-tools

# ---- boot / live ----
syslinux
memtest86+
memtest86+-efi
edk2-shell
grub
efibootmgr
os-prober

# ---- filesystems / disks ----
dosfstools
e2fsprogs
btrfs-progs
xfsprogs
ntfs-3g
exfatprogs
mtools
parted
gptfdisk
cryptsetup
lvm2

# ---- network / security / hardware ----
networkmanager
networkmanager-openvpn
wireless_tools
wpa_supplicant
modemmanager
ufw
bluez
bluez-utils
power-profiles-daemon
fwupd
zram-generator
cups
cups-filters
ghostscript
system-config-printer
xdg-user-dirs
xdg-utils

# ---- audio ----
pipewire
pipewire-alsa
pipewire-pulse
pipewire-jack
wireplumber
gst-plugin-pipewire
alsa-utils

# ---- graphics ----
mesa
vulkan-icd-loader
vulkan-radeon
vulkan-intel
intel-media-driver
xorg-server
xorg-xwayland

# ---- desktop: KDE Plasma ----
plasma-meta
sddm
sddm-kcm
plasma-systemmonitor
kde-gtk-config
breeze-gtk
xdg-desktop-portal-kde
xdg-desktop-portal-gtk
bluedevil
print-manager
konsole
dolphin
kate
ark
gwenview
okular
spectacle
kcalc
partitionmanager
kdeconnect
ffmpegthumbs
kdegraphics-thumbnailers
packagekit-qt6
flatpak

# ---- apps ----
firefox
vlc
libreoffice-fresh

# ---- codecs ----
ffmpeg
gst-plugins-base
gst-plugins-good
gst-plugins-bad
gst-plugins-ugly
gst-libav

# ---- fonts ----
noto-fonts
noto-fonts-emoji
noto-fonts-cjk
ttf-liberation
ttf-dejavu
ttf-jetbrains-mono-nerd

# ---- from the local AUR repo (built by this script) ----
yay-bin
calamares
CALYPSO_EOF

  # ---- pacman.conf used to BUILD the ISO (has the local AUR repo) -----------
  cat > "$PROFILE/pacman.conf" <<CALYPSO_EOF
[options]
HoldPkg           = pacman glibc
Architecture      = auto
ParallelDownloads = 5
SigLevel          = Required DatabaseOptional
LocalFileSigLevel = Optional

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist

[calypso-local]
SigLevel = Optional TrustAll
Server = file://$LOCALREPO
CALYPSO_EOF

  # ---- pacman.conf the INSTALLED system ships with --------------------------
  mkdir -p "$A/etc"
  cat > "$A/etc/pacman.conf" <<'CALYPSO_EOF'
[options]
HoldPkg           = pacman glibc
Architecture      = auto
CheckSpace
Color
ILoveCandy
VerbosePkgLists
ParallelDownloads = 10
SigLevel          = Required DatabaseOptional
LocalFileSigLevel = Optional

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist
CALYPSO_EOF

  # ---- identity / branding --------------------------------------------------
  cat > "$A/etc/os-release" <<'CALYPSO_EOF'
NAME="Calypso"
PRETTY_NAME="Calypso Linux"
ID=calypso
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;0;200;220"
HOME_URL="https://github.com/calypso-linux"
LOGO=calypso
CALYPSO_EOF
  printf 'Calypso Linux \\r (\\l)\n\n' > "$A/etc/issue"
  echo "calypso" > "$A/etc/hostname"

  mkdir -p "$A/usr/share/calypso" "$A/etc/fastfetch"

  # ASCII logo mark, no wordmark (shown at TTY login via /etc/motd)
  cat > "$A/usr/share/calypso/banner.txt" <<'CALYPSO_EOF'

          .       .
         / \     / \
        /   \   /   \
  .----'     '-'     '----.
   \       .-~~~-.       /
    \    .'  /|\  '.    /
     >--<   / | \   >--<
    /    '. \ | / .'    \
   /       '-~~~-'       \
  '----.     .-.     .----'
        \   /   \   /
         \ /     \ /
          '       '

CALYPSO_EOF
  cp "$A/usr/share/calypso/banner.txt" "$A/etc/motd"
  cat >> "$A/etc/motd" <<'CALYPSO_EOF'
  Install Calypso:  calypsoinstall  (terminal)   |   calypso-install  (graphical)

CALYPSO_EOF

  # ASCII logo mark for fastfetch, shell only ($1 = cyan spiral, $2 = blue ring)
  cat > "$A/usr/share/calypso/logo.txt" <<'CALYPSO_EOF'
        $2.       .
       $2/ \     / \
      $2/   \   /   \
$2.----'     $1'-'     $2'----.
 $2\       $1.-~~~-.       $2/
  $2\    $1.'  /|\  '.    $2/
   $2>--<   $1/ | \   $2>--<
  $2/    $1'. \ | / .'    $2\
 $2/       $1'-~~~-'       $2\
$2'----.     $1.-.     $2.----'
      $2\   /   \   /
       $2\ /     \ /
        $2'       '
CALYPSO_EOF

  cat > "$A/etc/fastfetch/config.jsonc" <<'CALYPSO_EOF'
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "file",
    "source": "/usr/share/calypso/logo.txt",
    "color": { "1": "cyan", "2": "blue" },
    "padding": { "top": 1, "right": 3 }
  },
  "modules": [
    "title", "separator", "os", "host", "kernel", "uptime", "packages",
    "shell", "de", "wm", "terminal", "cpu", "gpu", "memory", "disk",
    "break", "colors"
  ]
}
CALYPSO_EOF

  # ---- system tuning --------------------------------------------------------
  mkdir -p "$A/etc/systemd"
  cat > "$A/etc/systemd/zram-generator.conf" <<'CALYPSO_EOF'
[zram0]
zram-size = min(ram / 2, 8192)
compression-algorithm = zstd
CALYPSO_EOF

  mkdir -p "$A/etc/sysctl.d"
  cat > "$A/etc/sysctl.d/99-calypso.conf" <<'CALYPSO_EOF'
vm.swappiness = 100
vm.page-cluster = 0
CALYPSO_EOF

  mkdir -p "$A/etc/xdg/reflector"
  cat > "$A/etc/xdg/reflector/reflector.conf" <<'CALYPSO_EOF'
--save /etc/pacman.d/mirrorlist
--protocol https
--country Worldwide
--latest 20
--sort rate
CALYPSO_EOF

  mkdir -p "$A/etc/ufw"
  cat > "$A/etc/ufw/ufw.conf" <<'CALYPSO_EOF'
ENABLED=yes
LOGLEVEL=low
CALYPSO_EOF

  mkdir -p "$A/etc/default"
  cat > "$A/etc/default/grub" <<'CALYPSO_EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="Calypso"
GRUB_CMDLINE_LINUX_DEFAULT="quiet loglevel=3"
GRUB_CMDLINE_LINUX=""
GRUB_PRELOAD_MODULES="part_gpt part_msdos"
GRUB_TIMEOUT_STYLE=menu
GRUB_TERMINAL_INPUT=console
GRUB_GFXMODE=auto
GRUB_GFXPAYLOAD_LINUX=keep
GRUB_DISABLE_OS_PROBER=false
CALYPSO_EOF

  # ---- recovery boot menu (rescue/emergency shells, fallback initramfs, ...) ----
  mkdir -p "$A/etc/grub.d"
  cat > "$A/etc/grub.d/45_calypso_recovery" <<'CALYPSO_RECOVERY_EOF'
#!/bin/sh
# =============================================================================
#  Calypso recovery menu (/etc/grub.d/45_calypso_recovery)
#  Adds a "Calypso recovery options" submenu to the GRUB boot menu.
#  Run `sudo grub-mkconfig -o /boot/grub/grub.cfg` to regenerate the menu.
# =============================================================================
prefix="/usr"
exec_prefix="/usr"
datarootdir="/usr/share"
. "/usr/share/grub/grub-mkconfig_lib"

KERNEL_FILE="/boot/vmlinuz-linux"
INITRD_FILE="/boot/initramfs-linux.img"
FALLBACK_FILE="/boot/initramfs-linux-fallback.img"

[ -f "$KERNEL_FILE" ] && [ -f "$INITRD_FILE" ] || exit 0

if [ -z "${GRUB_DEVICE:-}" ]; then
  GRUB_DEVICE="`${grub_probe} --target=device /`"
fi
if [ -z "${GRUB_FS:-}" ]; then
  GRUB_FS="`${grub_probe} --device ${GRUB_DEVICE} --target=fs 2>/dev/null`"
fi
if [ -z "${GRUB_DEVICE_UUID:-}" ]; then
  GRUB_DEVICE_UUID="`${grub_probe} --device ${GRUB_DEVICE} --target=fs_uuid 2>/dev/null`"
fi
[ -n "${GRUB_DEVICE_UUID}" ] || exit 0

ROOTFLAGS=""
if [ "x${GRUB_FS}" = "xbtrfs" ]; then
  subvol="`make_system_path_relative_to_its_root /`"
  subvol="${subvol#/}"
  if [ -n "${subvol}" ]; then
    ROOTFLAGS="rootflags=subvol=${subvol}"
  fi
fi

KERNEL="`make_system_path_relative_to_its_root "${KERNEL_FILE}"`"
INITRD="`make_system_path_relative_to_its_root "${INITRD_FILE}"`"
FALLBACK="`make_system_path_relative_to_its_root "${FALLBACK_FILE}"`"
ACCESS="`prepare_grub_to_access_device ${GRUB_DEVICE}`"

BASE="root=UUID=${GRUB_DEVICE_UUID} rw ${ROOTFLAGS}"
FORCE="systemd.setenv=SYSTEMD_SULOGIN_FORCE=1"

entry() {
  # $1 = title, $2 = initramfs path, $3 = extra kernel parameters
  cat << EOF
	menuentry '$1' --class calypso --class gnu-linux --class os {
		insmod gzio
${ACCESS}
		echo 'Loading Linux ...'
		linux ${KERNEL} ${BASE} $3
		echo 'Loading initial ramdisk ...'
		initrd $2
	}
EOF
}

cat << EOF
submenu 'Calypso recovery options' --class calypso --class gnu-linux {
EOF

if [ -f "${FALLBACK_FILE}" ]; then
  entry 'Boot with the fallback initramfs (all drivers)' "${FALLBACK}" ""
fi
entry 'Rescue shell (root, no password needed)'   "${INITRD}" "${FORCE} systemd.unit=rescue.target"
entry 'Emergency shell (minimal, read-only root)' "${INITRD}" "${FORCE} systemd.unit=emergency.target"
entry 'Text mode only (no desktop)'               "${INITRD}" "systemd.unit=multi-user.target"
entry 'Safe graphics (nomodeset)'                 "${INITRD}" "nomodeset"
entry 'Verbose boot (show all messages)'          "${INITRD}" "loglevel=7 systemd.show_status=1"

cat << EOF
}
EOF
CALYPSO_RECOVERY_EOF

  # snapshot-on-every-package-change only makes sense on btrfs: masked by default,
  # calypsoinstall un-masks it when you pick btrfs
  mkdir -p "$A/etc/pacman.d/hooks"
  ln -sf /dev/null "$A/etc/pacman.d/hooks/05-snap-pac-pre.hook"
  ln -sf /dev/null "$A/etc/pacman.d/hooks/zz-snap-pac-post.hook"

  # ---- sudo -----------------------------------------------------------------
  mkdir -p "$A/etc/sudoers.d"
  echo '%wheel ALL=(ALL:ALL) ALL'      > "$A/etc/sudoers.d/10-wheel"
  echo 'liveuser ALL=(ALL) NOPASSWD: ALL' > "$A/etc/sudoers.d/10-liveuser"

  # ---- live user ------------------------------------------------------------
  echo 'liveuser:x:1000:1000:Live User:/home/liveuser:/bin/bash' >> "$A/etc/passwd"
  echo 'liveuser:x:1000:'                                        >> "$A/etc/group"
  echo 'liveuser:!::'                                            >> "$A/etc/gshadow"
  echo 'liveuser::14871::::::'                                   >> "$A/etc/shadow"
  sed -i 's/^root:[^:]*:/root:!*:/' "$A/etc/shadow"   # root locked, use sudo

  mkdir -p "$A/etc/sddm.conf.d"
  cat > "$A/etc/sddm.conf.d/autologin.conf" <<'CALYPSO_EOF'
[Autologin]
User=liveuser
Session=plasma
Relogin=false
CALYPSO_EOF

  # ---- services enabled in the live ISO (installer enables them on target) --
  local S="$A/etc/systemd/system"
  mkdir -p "$S/multi-user.target.wants" "$S/bluetooth.target.wants"
  ln -sf /usr/lib/systemd/system/graphical.target     "$S/default.target"
  ln -sf /usr/lib/systemd/system/sddm.service         "$S/display-manager.service"
  ln -sf /usr/lib/systemd/system/NetworkManager.service "$S/multi-user.target.wants/NetworkManager.service"
  ln -sf /usr/lib/systemd/system/bluetooth.service    "$S/bluetooth.target.wants/bluetooth.service"

  cat > "$S/calypso-firstboot.service" <<'CALYPSO_EOF'
[Unit]
Description=Calypso first boot setup (Flathub etc.)
After=network-online.target
Wants=network-online.target
ConditionPathExists=!/var/lib/calypso-firstboot.done

[Service]
Type=oneshot
ExecStart=/usr/local/bin/calypso-firstboot

[Install]
WantedBy=multi-user.target
CALYPSO_EOF

  mkdir -p "$A/usr/local/bin"
  cat > "$A/usr/local/bin/calypso-firstboot" <<'CALYPSO_EOF'
#!/bin/bash
# Runs once, with network, on the first boot of an installed Calypso system.
flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo || exit 0
systemctl enable --now reflector.timer 2>/dev/null || true
touch /var/lib/calypso-firstboot.done
CALYPSO_EOF

  cat > "$A/usr/local/bin/calypso-install" <<'CALYPSO_EOF'
#!/bin/bash
exec sudo -E calamares "$@"
CALYPSO_EOF

  # ---- calypsoinstall: terminal installer (like archinstall) -----------------
  cat > "$A/usr/local/bin/calypsoinstall" <<'CALYPSO_INSTALLER_EOF'
#!/usr/bin/env bash
# =============================================================================
#  calypsoinstall - Calypso Linux terminal installer
#
#  Installs the running live system onto a disk. No internet connection needed:
#  the installed system is a copy of the ISO's own root filesystem.
# =============================================================================
set -uo pipefail

VERSION="1.0"
MNT="/mnt"
SFS="/run/archiso/bootmnt/arch/x86_64/airootfs.sfs"
ISO_KERNEL="/run/archiso/bootmnt/arch/boot/x86_64/vmlinuz-linux"
SFSMNT="/run/calypso-sfs"
LOG="/tmp/calypsoinstall.log"
BACKTITLE="Calypso Linux installer"

c_cyan=$'\e[36m'; c_red=$'\e[31m'; c_off=$'\e[0m'

usage() {
  cat <<'EOF'
calypsoinstall - Calypso Linux terminal installer

Usage:  calypsoinstall [-h|--help] [-v|--version]

Run it from the Calypso live ISO. It asks for a disk, filesystem, hostname,
user, timezone, locale and keyboard layout, then installs Calypso to disk.
It can also transfer your files from Windows 11 or another Linux install.
Choose Cancel in any step to go back to the previous one.
EOF
}

case "${1:-}" in
  -h|--help)    usage; exit 0 ;;
  -v|--version) echo "calypsoinstall $VERSION"; exit 0 ;;
  "")           ;;
  *)            echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
esac

[[ $EUID -eq 0 ]] || exec sudo -E "$0" "$@"

die() { echo "${c_red}ERROR:${c_off} $*" >&2; echo "Log: $LOG" >&2; exit 1; }

[[ -r $SFS ]] || die "This installer must be run from the Calypso live ISO ($SFS not found)."
command -v dialog >/dev/null || die "'dialog' is missing from the live system."
[[ -t 0 && -t 1 ]] || die "Run calypsoinstall from a terminal."

if [[ -d /sys/firmware/efi/efivars ]]; then BOOTMODE=uefi; else BOOTMODE=bios; fi

# ---- globals filled in by the wizard ----------------------------------------
DISK=""; PARTMODE="auto"; ROOT_PART=""; ESP=""; ESP_FORMAT=1
FS="ext4"; NEWHOST="calypso"; NEWUSER=""; NEWPASS=""
TIMEZONE="UTC"; NEWLOCALE="en_US.UTF-8"; KEYMAP="us"
INSTALL_STARTED=0

# ---- dialog theme -----------------------------------------------------------
DIALOGRC="$(mktemp)"; export DIALOGRC
cat > "$DIALOGRC" <<'RC'
use_shadow = OFF
use_colors = ON
screen_color = (CYAN,BLACK,ON)
dialog_color = (WHITE,BLACK,OFF)
title_color = (CYAN,BLACK,ON)
border_color = (CYAN,BLACK,ON)
border2_color = (CYAN,BLACK,ON)
button_active_color = (BLACK,CYAN,ON)
button_inactive_color = (WHITE,BLACK,OFF)
button_key_active_color = (BLACK,CYAN,ON)
button_label_active_color = (BLACK,CYAN,ON)
item_selected_color = (BLACK,CYAN,ON)
tag_selected_color = (BLACK,CYAN,ON)
tag_color = (CYAN,BLACK,ON)
tag_key_color = (CYAN,BLACK,ON)
tag_key_selected_color = (BLACK,CYAN,ON)
check_selected_color = (BLACK,CYAN,ON)
inputbox_color = (WHITE,BLACK,OFF)
inputbox_border_color = (CYAN,BLACK,ON)
menubox_color = (WHITE,BLACK,OFF)
menubox_border_color = (CYAN,BLACK,ON)
position_indicator_color = (CYAN,BLACK,ON)
RC

# dialog draws on the tty and prints the user's answer on our stdout
dlg() { dialog --backtitle "$BACKTITLE" "$@" 2>&1 >/dev/tty; }
msg() { dlg --title "${2:-Calypso}" --msgbox "$1" 9 64; }

# ---- file transfer (migrate files from an existing Windows / Linux install) --
TRANSFER=0
declare -A SRC_DEV SRC_FST SRC_KIND SRC_REL SRC_NAME SRC_DESC
SRC_IDS=(); TR_CATS=(); TR_MODE="merge"; TRANSFER_SUMMARY="no"
SRC_ROOT="/run/calypso-src"

umount_src_mounts() {
  local m
  for m in "$SRC_ROOT"/*; do
    [[ -d $m ]] || continue
    mountpoint -q "$m" && umount "$m" 2>/dev/null
    rmdir "$m" 2>/dev/null
  done
}
close_src_maps() {
  local m
  for m in /dev/mapper/calypso-src-*; do
    [[ -e $m ]] && cryptsetup close "${m##*/}" 2>/dev/null
  done
}

# mount a source read-only (never writes to the old system); prints the mount point
mount_src() {
  local dev=$1 fst=$2 mp o
  mp="$SRC_ROOT/${dev##*/}"
  mkdir -p "$mp"
  if mountpoint -q "$mp"; then echo "$mp"; return 0; fi
  case "$fst" in
    ntfs)
      mount -t ntfs3 -o ro,nosuid,nodev "$dev" "$mp" 2>>"$LOG" ||
      mount -t ntfs-3g -o ro,nosuid,nodev "$dev" "$mp" 2>>"$LOG" || return 1 ;;
    *)
      for o in ro ro,noload ro,norecovery ro,rescue=nologreplay; do
        mount -o "$o,nosuid,nodev" "$dev" "$mp" 2>>"$LOG" && { echo "$mp"; return 0; }
      done
      return 1 ;;
  esac
  echo "$mp"
}

# unlock a BitLocker / LUKS partition (read-only); prints the device to mount
unlock_src() {
  local dev=$1 fst=$2 name pw
  name="calypso-src-${dev##*/}"
  if [[ -e /dev/mapper/$name ]]; then echo "/dev/mapper/$name"; return 0; fi
  pw=$(dlg --insecure --title "Encrypted drive" --passwordbox \
    "Password for $dev ($fst).\n\nBitLocker: enter the password or the 48-digit recovery key." 11 68) || return 1
  if [[ $fst == BitLocker ]]; then
    printf '%s' "$pw" | cryptsetup bitlkOpen --readonly "$dev" "$name" --key-file=- >>"$LOG" 2>&1 || return 1
  else
    printf '%s' "$pw" | cryptsetup open --readonly "$dev" "$name" --key-file=- >>"$LOG" 2>&1 || return 1
  fi
  echo "/dev/mapper/$name"
}

# where a user's folder lives in an old Linux profile (honours localized XDG names)
xdg_dir() {
  local base=$1 cat=$2 line v
  if [[ -r $base/.config/user-dirs.dirs ]] && line=$(grep -m1 "^XDG_${cat^^}_DIR=" "$base/.config/user-dirs.dirs"); then
    v=${line#*=}; v=${v//\"/}; v=${v#\$HOME/}
    echo "$base/$v"; return
  fi
  echo "$base/$cat"
}

human() { numfmt --to=iec --suffix=B "${1:-0}" 2>/dev/null || echo "${1:-0} bytes"; }

cleanup() {
  rm -f "$DIALOGRC"
  umount_src_mounts
  close_src_maps
  if (( INSTALL_STARTED )); then
    umount -R "$MNT" 2>/dev/null
    mountpoint -q "$SFSMNT" 2>/dev/null && umount "$SFSMNT" 2>/dev/null
  fi
}
trap cleanup EXIT

# =============================================================================
#  Wizard steps. Each returns 0 to continue, 1 to go back.
# =============================================================================
step_welcome() {
  dlg --title "Welcome to Calypso" --yes-label "Start" --no-label "Quit" --yesno \
"Welcome to the Calypso Linux installer.

Boot mode: ${BOOTMODE^^}

Calypso will be installed straight from this ISO, so no internet connection is needed. Choose Cancel / Back in any step to return to the previous one." 14 66
}

step_disk() {
  local bootdev bootdisk="" items=() name size model opts=()
  bootdev=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null || true)
  if [[ -n $bootdev ]]; then
    bootdisk=$(lsblk -no PKNAME "$bootdev" 2>/dev/null | head -n1)
    [[ -n $bootdisk ]] || bootdisk=${bootdev##*/}
  fi
  while read -r name size; do
    [[ ${name##*/} == "$bootdisk" ]] && continue
    model=$(lsblk -dno MODEL "$name" 2>/dev/null | sed 's/ *$//')
    items+=("$name" "$size  ${model:-disk}")
  done < <(lsblk -dpnr -o NAME,SIZE,TYPE | awk '$3=="disk" && $1 !~ /zram|\/loop|\/sr[0-9]/ && $2 != "0B" {print $1, $2}')

  if ((${#items[@]} == 0)); then
    msg "No installable disks were found." "No disks"
    return 1
  fi
  [[ -n $DISK ]] && opts=(--default-item "$DISK")
  DISK=$(dlg --title "Select disk" "${opts[@]}" --menu \
    "Choose the disk to install Calypso on:" 18 70 8 "${items[@]}") || return 1
}

step_partmode() {
  local pm
  pm=$(dlg --title "Partitioning" --default-item "$PARTMODE" --menu \
    "How should $DISK be partitioned?" 13 76 2 \
    auto   "Erase the whole disk and partition it automatically" \
    manual "Partition it myself (cfdisk), then pick the partitions") || return 1
  PARTMODE=$pm
  [[ $PARTMODE == manual ]] || return 0

  dlg --title "Manual partitioning" --msgbox \
"cfdisk will open now. Create at least a root partition.
$( [[ $BOOTMODE == uefi ]] && echo "UEFI: also create (or reuse) an EFI System partition (FAT32, ~512M)." \
                           || echo "BIOS + GPT: also create a 1M partition of type 'BIOS boot'." )

Write your changes and quit cfdisk when you are done." 13 70
  cfdisk "$DISK" </dev/tty >/dev/tty 2>/dev/tty
  udevadm settle; partprobe "$DISK" 2>/dev/null; sleep 1

  local items=() name size fstype
  while read -r name size fstype; do
    items+=("$name" "$size  ${fstype:-unformatted}")
  done < <(lsblk -lpn -o NAME,SIZE,TYPE,FSTYPE "$DISK" | awk '$3=="part"{print $1, $2, $4}')
  if ((${#items[@]} == 0)); then
    msg "No partitions found on $DISK." "Manual partitioning"
    return 1
  fi

  ROOT_PART=$(dlg --title "Root partition" --menu \
    "Choose the partition for Calypso's root filesystem (it will be FORMATTED):" 18 70 8 "${items[@]}") || return 1

  if [[ $BOOTMODE == uefi ]]; then
    ESP=$(dlg --title "EFI partition" --menu \
      "Choose the EFI System Partition:" 18 70 8 "${items[@]}") || return 1
    if [[ $ESP == "$ROOT_PART" ]]; then
      msg "The EFI and root partitions must be different." "Error"; return 1
    fi
    if [[ $(lsblk -dno FSTYPE "$ESP") != vfat ]]; then
      ESP_FORMAT=1
    elif dlg --title "EFI partition" --defaultno --yesno \
      "Format the EFI partition?\n\nChoose No to keep it as is (needed if other operating systems boot from it)." 10 64; then
      ESP_FORMAT=1
    else
      ESP_FORMAT=0
    fi
  else
    if [[ $(lsblk -dno PTTYPE "$DISK") == gpt ]] && \
       ! lsblk -lno PARTTYPE "$DISK" | grep -qi '21686148-6449-6e6f-744e-656564454649'; then
      msg "BIOS boot on a GPT disk needs a 1M partition of type 'BIOS boot'. Go back and add one." "Missing BIOS boot partition"
      return 1
    fi
  fi
}

step_fs() {
  local f
  f=$(dlg --title "Filesystem" --default-item "$FS" --menu \
    "Filesystem for the root partition:" 13 70 3 \
    ext4  "Reliable and simple (recommended)" \
    btrfs "Snapshots-ready, zstd compression, @ and @home subvolumes" \
    xfs   "High-performance journaling filesystem") || return 1
  FS=$f
}

step_host() {
  local h
  while true; do
    h=$(dlg --title "Hostname" --inputbox "Computer name (hostname):" 9 60 "$NEWHOST") || return 1
    [[ $h =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,62})$ ]] && break
    msg "Use only letters, digits and '-', and start with a letter or digit." "Invalid hostname"
  done
  NEWHOST=$h
}

step_user() {
  local u p1 p2
  while true; do
    u=$(dlg --title "User account" --inputbox \
      "Username (lowercase letters, digits, '-' and '_'):" 9 60 "$NEWUSER") || return 1
    if [[ $u == root ]]; then msg "Pick a different name; root stays locked and you use sudo." "Invalid username"; continue; fi
    [[ $u =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && break
    msg "Invalid username." "User account"
  done
  while true; do
    p1=$(dlg --insecure --title "Password for $u" --passwordbox \
      "Password (also used for sudo):" 9 60) || return 1
    p2=$(dlg --insecure --title "Password for $u" --passwordbox \
      "Repeat the password:" 9 60) || return 1
    if [[ -z $p1 ]]; then msg "The password cannot be empty." "Password"; continue; fi
    [[ $p1 == "$p2" ]] && break
    msg "The passwords do not match. Try again." "Password"
  done
  NEWUSER=$u; NEWPASS=$p1
}

step_tz() {
  local tab=/usr/share/zoneinfo/zone.tab region zone regions=() zones=() r z
  [[ -r $tab ]] || { TIMEZONE=UTC; return 0; }
  while read -r r; do regions+=("$r" "$r"); done < <(awk '!/^#/{split($3,a,"/"); print a[1]}' "$tab" | sort -u)
  while true; do
    region=$(dlg --title "Timezone" --menu "Choose your region:" 20 50 12 \
      UTC "UTC (no region)" "${regions[@]}") || return 1
    if [[ $region == UTC ]]; then TIMEZONE=UTC; return 0; fi
    zones=()
    while read -r z; do zones+=("$z" ""); done < <(awk -v r="$region" '!/^#/ && index($3, r "/")==1 {print $3}' "$tab" | sort)
    if zone=$(dlg --title "Timezone ($region)" --menu "Choose your city:" 20 56 12 "${zones[@]}"); then
      TIMEZONE=$zone; return 0
    fi
  done
}

step_locale() {
  local items=() l
  while read -r l; do items+=("$l" ""); done < <(grep -oE '^#?[a-z]{2,3}_[A-Z]{2}\.UTF-8' /etc/locale.gen | sed 's/^#//' | sort -u)
  ((${#items[@]})) || items=("en_US.UTF-8" "")
  NEWLOCALE=$(dlg --title "Locale" --default-item "$NEWLOCALE" --menu \
    "System language / locale:" 20 50 12 "${items[@]}") || return 1
}

step_keymap() {
  local items=() k
  while read -r k; do items+=("$k" ""); done < <(find /usr/share/kbd/keymaps -type f -name '*.map.gz' -printf '%f\n' 2>/dev/null | sed 's/\.map\.gz$//' | sort -u)
  ((${#items[@]})) || items=("us" "")
  KEYMAP=$(dlg --title "Keyboard layout" --default-item "$KEYMAP" --menu \
    "Keyboard layout:" 20 50 12 "${items[@]}") || return 1
  loadkeys "$KEYMAP" 2>/dev/null || true
}

# ---- scan other drives for Windows / Linux profiles and data drives ----------
scan_sources() {
  local line NAME FSTYPE SIZE LABEL PKNAME TYPE dev fst m root osname u h n=0 id name desc
  local bootdev bootdisk="" items=() have_profiles=0
  umount_src_mounts
  bootdev=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null || true)
  if [[ -n $bootdev ]]; then
    bootdisk=$(lsblk -no PKNAME "$bootdev" 2>/dev/null | head -n1)
    [[ -n $bootdisk ]] || bootdisk=${bootdev##*/}
  fi

  if [[ $PARTMODE == auto ]] && lsblk -lno FSTYPE "$DISK" 2>/dev/null | grep -qiE '^(ntfs|BitLocker)$'; then
    msg "Windows data on $DISK will be ERASED by automatic partitioning, so it cannot be transferred.\n\nTo keep it: go back and pick Manual partitioning or a different disk." "Heads up"
  fi

  dlg --infobox "Looking for other systems and drives..." 5 50

  add_profile() {   # kind rel user osname
    local k=$1 r=$2 usr=$3 os=$4
    id="s$((n++))"
    SRC_DEV[$id]=$dev; SRC_FST[$id]=$fst; SRC_KIND[$id]=$k; SRC_REL[$id]=$r
    SRC_NAME[$id]=$(printf '%s' "$os-$usr" | tr -c 'A-Za-z0-9._-' '_')
    SRC_DESC[$id]="$os user '$usr'  [${NAME##*/} $SIZE]"
    items+=("$id" "${SRC_DESC[$id]}" on)
    have_profiles=1
  }

  while read -r line; do
    eval "$line"
    [[ $TYPE == part ]] || continue
    [[ -n $bootdisk && ${PKNAME##*/} == "$bootdisk" ]] && continue
    [[ $PARTMODE == auto && ${PKNAME##*/} == "${DISK##*/}" ]] && continue
    [[ -n $ROOT_PART && $NAME == "$ROOT_PART" ]] && continue
    [[ $BOOTMODE == uefi && $ESP_FORMAT == 1 && -n $ESP && $NAME == "$ESP" ]] && continue
    case "$FSTYPE" in
      ntfs|ext2|ext3|ext4|btrfs|xfs|f2fs|exfat|BitLocker|crypto_LUKS) ;;
      *) continue ;;
    esac

    dev=$NAME; fst=$FSTYPE
    if [[ $fst == BitLocker || $fst == crypto_LUKS ]]; then
      dlg --title "Encrypted drive" --yesno \
        "$NAME ($SIZE${LABEL:+, $LABEL}) is encrypted ($fst).\n\nUnlock it to look for files?" 10 66 || continue
      dev=$(unlock_src "$NAME" "$fst") || { msg "Could not unlock $NAME (wrong password?)." "Encrypted drive"; continue; }
      fst=$(lsblk -dno FSTYPE "$dev" 2>/dev/null)
      case "$fst" in
        ntfs|ext2|ext3|ext4|btrfs|xfs|f2fs|exfat) ;;
        *) msg "Unsupported filesystem inside $NAME ($fst)." "Encrypted drive"; continue ;;
      esac
    fi

    m=$(mount_src "$dev" "$fst") || continue

    if [[ -d $m/Windows/System32 && -d $m/Users ]]; then
      for u in "$m"/Users/*/; do
        name=${u%/}; name=${name##*/}
        case "$name" in Public|Default|"Default User"|"All Users"|defaultuser0) continue ;; esac
        add_profile win "/Users/$name" "$name" "Windows"
      done
    elif [[ -r $m/etc/os-release || -r $m/@/etc/os-release ]]; then
      root=$m; [[ -r $m/@/etc/os-release ]] && root="$m/@"
      osname=$(grep -m1 '^PRETTY_NAME=' "$root/etc/os-release" 2>/dev/null | cut -d= -f2- | tr -d '"')
      osname=${osname:-Linux}
      for h in "/home" "/@home"; do
        [[ -d $m$h ]] || continue
        for u in "$m$h"/*/; do
          name=${u%/}; name=${name##*/}
          [[ $name == lost+found || $name == '*' ]] && continue
          add_profile linux "$h/$name" "$name" "$osname"
        done
      done
    elif compgen -G "$m/*/.bashrc" >/dev/null || compgen -G "$m/*/.config" >/dev/null; then
      for u in "$m"/*/; do   # a separate /home partition
        name=${u%/}; name=${name##*/}
        [[ $name == lost+found ]] && continue
        add_profile linux "/$name" "$name" "Linux /home"
      done
    elif [[ ! -d $m/Recovery ]] && [[ -n $(ls -A "$m" 2>/dev/null | grep -v -E '^(lost\+found|System Volume Information|\$RECYCLE\.BIN)$' | head -n1) ]]; then
      id="s$((n++))"
      SRC_DEV[$id]=$dev; SRC_FST[$id]=$fst; SRC_KIND[$id]=data; SRC_REL[$id]=""
      SRC_NAME[$id]=$(printf '%s' "Drive-${LABEL:-${NAME##*/}}" | tr -c 'A-Za-z0-9._-' '_')
      SRC_DESC[$id]="Whole data drive '${LABEL:-${NAME##*/}}'  [${NAME##*/} $SIZE]"
      items+=("$id" "${SRC_DESC[$id]}" off)
    fi
    umount "$m" 2>/dev/null
  done < <(lsblk -Ppno NAME,FSTYPE,SIZE,LABEL,PKNAME,TYPE 2>/dev/null)

  if ((${#items[@]} == 0)); then
    msg "No Windows or Linux profiles and no data drives were found on the other drives of this computer." "Nothing to transfer"
    return 2
  fi

  local sel
  sel=$(dlg --title "What to transfer" --separate-output --checklist \
    "Pick what to bring over (Space = toggle, Enter = confirm):" 20 84 10 "${items[@]}") || return 1
  SRC_IDS=()
  while read -r id; do [[ -n $id ]] && SRC_IDS+=("$id"); done <<<"$sel"
  ((${#SRC_IDS[@]})) || return 2
  return 0
}

step_transfer() {
  local ans rc cats id any_profile=0 any_win=0 c
  ans=$(dlg --title "Transfer files" --default-item "$([[ $TRANSFER == 1 ]] && echo yes || echo no)" --menu \
    "Bring your files over from an existing Windows or Linux install on this computer?" 12 76 2 \
    no  "No, start fresh" \
    yes "Yes, transfer files from Windows 11 or another Linux") || return 1
  TRANSFER=0; TRANSFER_SUMMARY="no"
  [[ $ans == yes ]] || return 0

  scan_sources; rc=$?
  (( rc == 1 )) && return 1
  (( rc == 2 )) && return 0

  for id in "${SRC_IDS[@]}"; do
    [[ ${SRC_KIND[$id]} == data ]] || any_profile=1
    [[ ${SRC_KIND[$id]} == win ]] && any_win=1
  done

  TR_CATS=()
  if (( any_profile )); then
    cats=$(dlg --title "Folders to transfer" --separate-output --checklist \
      "Which folders should be copied from each user profile?" 18 76 8 \
      Documents "Documents" on \
      Desktop   "Desktop" on \
      Downloads "Downloads" on \
      Pictures  "Pictures" on \
      Music     "Music" on \
      Videos    "Videos" on \
      Other     "Everything else in the profile (no app settings)" off \
      Dotfiles  "Linux settings (.config, .ssh, ...) saved to ~/Transfer" off) || return 1
    while read -r c; do [[ -n $c ]] && TR_CATS+=("$c"); done <<<"$cats"
  fi

  if (( any_win )); then
    msg "Windows 11 often keeps Documents, Desktop and Pictures in OneDrive. Files that are 'online-only' exist just in the cloud and cannot be read from here; only files already stored on this PC are copied." "OneDrive"
  fi

  TR_MODE=merge
  if (( ${#SRC_IDS[@]} > 1 )); then
    TR_MODE=$(dlg --title "Where to put the files" --default-item merge --menu \
      "Several sources were selected. How should they be arranged?" 12 78 2 \
      merge    "Merge into my Documents, Pictures, ... folders" \
      separate "Keep each source apart inside ~/Transfer") || return 1
  fi

  TRANSFER=1
  TRANSFER_SUMMARY="${#SRC_IDS[@]} source(s), $TR_MODE"
}

step_confirm() {
  local target
  if [[ $PARTMODE == auto ]]; then
    target="ALL DATA ON $DISK WILL BE ERASED."
  else
    target="$ROOT_PART will be FORMATTED$( [[ $BOOTMODE == uefi && $ESP_FORMAT == 1 ]] && echo " (and $ESP)" )."
  fi
  dlg --title "Ready to install" --defaultno --yes-label "Install" --no-label "Back" --yesno \
"Disk:        $DISK  ($PARTMODE partitioning)
Boot mode:   ${BOOTMODE^^}
Filesystem:  $FS
Hostname:    $NEWHOST
User:        $NEWUSER  (administrator via sudo)
Timezone:    $TIMEZONE
Locale:      $NEWLOCALE
Keyboard:    $KEYMAP
Transfer:    $TRANSFER_SUMMARY

$target
This cannot be undone." 19 68
}

# =============================================================================
#  Installation
# =============================================================================
step() { echo; echo "${c_cyan}==>${c_off} $*"; }
run()  { printf '+ %s\n' "$*" >>"$LOG"; "$@" >>"$LOG" 2>&1 || die "Command failed: $*"; }
chr()  { run arch-chroot "$MNT" "$@"; }

partname() { case "$DISK" in *[0-9]) echo "${DISK}p$1" ;; *) echo "${DISK}$1" ;; esac; }
wait_for() { local i; for i in {1..30}; do [[ -b $1 ]] && return 0; sleep 0.5; done; return 1; }

free_disk() {
  local p
  while read -r p; do umount "$p" 2>/dev/null; swapoff "$p" 2>/dev/null; done < <(lsblk -lnpo NAME "$DISK" | tac)
}

do_partition() {
  step "Partitioning $DISK"
  free_disk
  if [[ $PARTMODE == auto ]]; then
    run wipefs -af "$DISK"
    run sgdisk --zap-all "$DISK"
    if [[ $BOOTMODE == uefi ]]; then
      run sgdisk -n 1:0:+512M -t 1:ef00 -c 1:EFI -n 2:0:0 -t 2:8300 -c 2:Calypso "$DISK"
      ESP=$(partname 1); ROOT_PART=$(partname 2); ESP_FORMAT=1
    else
      run sgdisk -n 1:0:+1M -t 1:ef02 -c 1:BIOSboot -n 2:0:0 -t 2:8300 -c 2:Calypso "$DISK"
      ROOT_PART=$(partname 2)
    fi
    partprobe "$DISK" 2>/dev/null; udevadm settle
    wait_for "$ROOT_PART" || die "Partition $ROOT_PART did not appear."
  else
    umount "$ROOT_PART" 2>/dev/null; [[ -n $ESP ]] && umount "$ESP" 2>/dev/null
  fi
}

do_format_mount() {
  step "Formatting and mounting ($FS)"
  case "$FS" in
    ext4) run mkfs.ext4 -F -L Calypso "$ROOT_PART"; run mount "$ROOT_PART" "$MNT" ;;
    xfs)  run mkfs.xfs -f -L Calypso "$ROOT_PART";  run mount "$ROOT_PART" "$MNT" ;;
    btrfs)
      run mkfs.btrfs -f -L Calypso "$ROOT_PART"
      run mount "$ROOT_PART" "$MNT"
      run btrfs subvolume create "$MNT/@"
      run btrfs subvolume create "$MNT/@home"
      run umount "$MNT"
      run mount -o subvol=@,compress=zstd,noatime "$ROOT_PART" "$MNT"
      run mkdir -p "$MNT/home"
      run mount -o subvol=@home,compress=zstd,noatime "$ROOT_PART" "$MNT/home"
      ;;
  esac
  if [[ $BOOTMODE == uefi ]]; then
    (( ESP_FORMAT )) && run mkfs.fat -F32 -n EFI "$ESP"
    run mkdir -p "$MNT/boot/efi"
    run mount "$ESP" "$MNT/boot/efi"
  fi
}

do_copy_system() {
  step "Copying Calypso to disk (this takes a few minutes)"
  run mkdir -p "$SFSMNT"
  run mount -t squashfs -o ro,loop "$SFS" "$SFSMNT"
  rsync -aHAXx --numeric-ids --info=progress2,stats0 "$SFSMNT"/ "$MNT"/ 2>>"$LOG" \
    || die "Copying the system failed."
  run umount "$SFSMNT"

  [[ -f $MNT/boot/vmlinuz-linux ]] || run cp "$ISO_KERNEL" "$MNT/boot/vmlinuz-linux"
  genfstab -U "$MNT" > "$MNT/etc/fstab" 2>>"$LOG" || die "genfstab failed."
  rm -f "$MNT/etc/machine-id" "$MNT/var/lib/dbus/machine-id"
  systemd-machine-id-setup --root="$MNT" >>"$LOG" 2>&1 || : > "$MNT/etc/machine-id"
}

do_configure() {
  step "Configuring the system"

  # remove live-session leftovers first so the new user gets UID 1000
  chr /usr/local/bin/calypso-pre-initcpio
  chr /usr/local/bin/calypso-post-install

  echo "$NEWHOST" > "$MNT/etc/hostname"
  printf '127.0.0.1\tlocalhost\n::1\t\tlocalhost\n127.0.1.1\t%s\n' "$NEWHOST" > "$MNT/etc/hosts"

  ln -sf "/usr/share/zoneinfo/$TIMEZONE" "$MNT/etc/localtime"
  arch-chroot "$MNT" hwclock --systohc >>"$LOG" 2>&1 || true

  sed -i "s/^#\(${NEWLOCALE} UTF-8\)/\1/;s/^#\(en_US\.UTF-8 UTF-8\)/\1/" "$MNT/etc/locale.gen"
  chr locale-gen
  echo "LANG=$NEWLOCALE" > "$MNT/etc/locale.conf"

  echo "KEYMAP=$KEYMAP" > "$MNT/etc/vconsole.conf"
  local xl=${KEYMAP%%[-_.]*}
  [[ $xl == uk ]] && xl=gb
  if [[ -e /usr/share/X11/xkb/symbols/$xl ]]; then
    mkdir -p "$MNT/etc/X11/xorg.conf.d"
    cat > "$MNT/etc/X11/xorg.conf.d/00-keyboard.conf" <<EOF
Section "InputClass"
        Identifier "system-keyboard"
        MatchIsKeyboard "on"
        Option "XkbLayout" "$xl"
EndSection
EOF
  fi

  step "Creating user $NEWUSER"
  local g groups=""
  for g in wheel users audio video network storage lp optical scanner; do
    grep -q "^$g:" "$MNT/etc/group" && groups+="$g,"
  done
  chr useradd -m -G "${groups%,}" -s /bin/bash "$NEWUSER"
  printf '%s:%s\n' "$NEWUSER" "$NEWPASS" | arch-chroot "$MNT" chpasswd >>"$LOG" 2>&1 \
    || die "Could not set the password."

  step "Enabling services"
  local u
  for u in NetworkManager.service sddm.service; do
    chr systemctl enable "$u"
  done
  for u in bluetooth.service cups.socket ufw.service power-profiles-daemon.service \
           systemd-timesyncd.service fstrim.timer reflector.timer calypso-firstboot.service; do
    arch-chroot "$MNT" systemctl enable "$u" >>"$LOG" 2>&1 || echo "  (skipped $u)"
  done
}

do_snapshots() {
  [[ $FS == btrfs ]] || return 0
  step "Setting up system snapshots (btrfs)"
  local u ok=1
  arch-chroot "$MNT" snapper --no-dbus -c root create-config / >>"$LOG" 2>&1 || ok=0
  if (( ok )); then
    # snapshots before/after every package change (the hooks are masked on non-btrfs systems)
    rm -f "$MNT/etc/pacman.d/hooks/05-snap-pac-pre.hook" "$MNT/etc/pacman.d/hooks/zz-snap-pac-post.hook"
    arch-chroot "$MNT" snapper --no-dbus -c root set-config \
      TIMELINE_CREATE=no NUMBER_LIMIT=15 NUMBER_LIMIT_IMPORTANT=5 >>"$LOG" 2>&1 || true
    arch-chroot "$MNT" snapper --no-dbus -c root create -d "Fresh install of Calypso" >>"$LOG" 2>&1 || true
    for u in snapper-cleanup.timer grub-btrfsd.service; do
      arch-chroot "$MNT" systemctl enable "$u" >>"$LOG" 2>&1 || echo "  (skipped $u)"
    done
  else
    echo "  (snapshots could not be set up; the install continues without them)"
  fi
}

do_bootloader() {
  step "Building initramfs"
  chr mkinitcpio -P

  step "Installing the GRUB bootloader"
  if [[ $BOOTMODE == uefi ]]; then
    arch-chroot "$MNT" grub-install --target=x86_64-efi --efi-directory=/boot/efi \
      --bootloader-id=Calypso --recheck >>"$LOG" 2>&1 || echo "  (NVRAM entry could not be written; using the fallback path)"
    chr grub-install --target=x86_64-efi --efi-directory=/boot/efi --removable --recheck
  else
    chr grub-install --target=i386-pc --recheck "$DISK"
  fi
  chr grub-mkconfig -o /boot/grub/grub.cfg
}

need_bytes() {
  local t=0 d s
  for d in "$@"; do
    s=$(du -sbx "$d" 2>/dev/null | awk '{print $1}')
    t=$((t + ${s:-0}))
  done
  echo "$t"
}

rsync_job() {   # kind fstype src dst
  local k=$1 f=$2 s=$3 d=$4 fl ex=() c
  case "$f" in
    ntfs|exfat) fl=(-rt --chmod=D755,F644) ;;
    *)          fl=(-rlptD --safe-links --no-o --no-g) ;;
  esac
  case "$k" in
    other)
      ex+=(--exclude=/AppData --exclude='/NTUSER*' --exclude='/ntuser*' --exclude='/Application Data'
           --exclude='/Local Settings' --exclude=/Cookies --exclude=/NetHood --exclude=/PrintHood
           --exclude=/Recent --exclude=/SendTo --exclude='/Start Menu' --exclude=/Templates
           --exclude='/My Documents' --exclude='/OneDrive*' --exclude=/desktop.ini --exclude='/.*' --exclude=/snap)
      for c in Documents Desktop Downloads Pictures Music Videos; do ex+=("--exclude=/$c"); done ;;
    dots)
      ex+=(--exclude=/.cache --exclude=/.local/share/Trash --include='/.*' --include='/.*/**' --exclude='/*') ;;
  esac
  rsync "${fl[@]}" --ignore-existing --info=progress2,stats0 "${ex[@]}" "$s"/ "$d"/ 2>>"$LOG" \
    || echo "  (some files could not be copied; see $LOG)"
}

do_transfer() {
  (( TRANSFER )) || return 0
  step "Transferring your files"
  local home="$MNT/home/$NEWUSER" id kind name m base tdir cat s dest i ids need avail
  local JS=() JD=() JK=() JF=()
  add_job() { JK+=("$1"); JF+=("$2"); JS+=("$3"); JD+=("$4"); }

  for id in "${SRC_IDS[@]}"; do
    kind=${SRC_KIND[$id]}; name=${SRC_NAME[$id]}
    m=$(mount_src "${SRC_DEV[$id]}" "${SRC_FST[$id]}") || { echo "  (could not mount, skipped: ${SRC_DESC[$id]})"; continue; }
    base="$m${SRC_REL[$id]}"; tdir="$home/Transfer/$name"
    if [[ $kind == data ]]; then
      add_job data "${SRC_FST[$id]}" "$base" "$tdir"; continue
    fi
    for cat in "${TR_CATS[@]}"; do
      case "$cat" in
        Other)    add_job other "${SRC_FST[$id]}" "$base" "$tdir/Other" ;;
        Dotfiles) [[ $kind == linux ]] && add_job dots "${SRC_FST[$id]}" "$base" "$tdir/dotfiles" ;;
        *)
          dest="$home/$cat"; [[ $TR_MODE == separate ]] && dest="$tdir/$cat"
          if [[ $kind == win ]]; then
            for s in "$base/$cat" "$base"/OneDrive*/"$cat"; do
              [[ -d $s ]] && add_job plain "${SRC_FST[$id]}" "$s" "$dest"
            done
          else
            s=$(xdg_dir "$base" "$cat")
            [[ -d $s ]] && add_job plain "${SRC_FST[$id]}" "$s" "$dest"
          fi ;;
      esac
    done
  done

  if ((${#JS[@]} == 0)); then echo "  (nothing to copy)"; return 0; fi

  echo "  Checking sizes..."
  need=$(need_bytes "${JS[@]}")
  avail=$(df -B1 --output=avail "$MNT/home" 2>/dev/null | tail -n1 | tr -d ' ')
  if (( need > ${avail:-0} )); then
    echo "${c_red}  Not enough free space: need about $(human "$need"), have $(human "${avail:-0}").${c_off}"
    echo "  The transfer was skipped. Calypso is installed; copy your files over later from the old drive."
    return 0
  fi

  for ((i = 0; i < ${#JS[@]}; i++)); do
    mkdir -p "${JD[i]}"
    echo "  ${JS[i]#"$SRC_ROOT"/}  ->  ${JD[i]#"$MNT"}"
    rsync_job "${JK[i]}" "${JF[i]}" "${JS[i]}" "${JD[i]}"
  done

  ids=$(awk -F: -v u="$NEWUSER" '$1==u{print $3":"$4}' "$MNT/etc/passwd")
  [[ -n $ids ]] && chown -R "$ids" "$home"
  umount_src_mounts
  echo "  Done. Your files are in your home folder (extras are in ~/Transfer)."
}

do_install() {
  INSTALL_STARTED=1
  : > "$LOG"
  clear
  echo "${c_cyan}Calypso Linux installer${c_off}  -  log: $LOG"
  umount -R "$MNT" 2>/dev/null
  do_partition
  do_format_mount
  do_copy_system
  do_configure
  do_snapshots
  do_bootloader
  do_transfer

  step "Finishing up"
  sync
  umount -R "$MNT" || die "Could not unmount $MNT."
  INSTALL_STARTED=0
  echo
  echo "${c_cyan}Calypso is installed.${c_off}"
  if dlg --title "Done" --yes-label "Reboot" --no-label "Stay" --yesno \
     "Calypso was installed successfully.\n\nRemove the installation medium, then reboot into your new system." 10 62; then
    reboot
  fi
  clear
  echo "Installation finished. Run 'reboot' when you are ready."
}

# =============================================================================
#  Main: run the wizard (Cancel = one step back), then install
# =============================================================================
STEPS=(step_welcome step_disk step_partmode step_fs step_host step_user
       step_tz step_locale step_keymap step_transfer step_confirm)
i=0
while (( i < ${#STEPS[@]} )); do
  if "${STEPS[i]}"; then
    i=$((i + 1))
  elif (( i == 0 )); then
    clear; echo "Installation cancelled."; exit 0
  else
    i=$((i - 1))
  fi
done

do_install
CALYPSO_INSTALLER_EOF

  # ---- calp: package manager front-end (pacman + AUR) ------------------------
  cat > "$A/usr/local/bin/calp" <<'CALYPSO_CALP_EOF'
#!/usr/bin/env bash
# =============================================================================
#  calp - Calypso package manager (pacman + AUR in one command)
#
#    sudo calp -S firefox     install (official repos first, then the AUR)
#    sudo calp -Syu           update the whole system (repos + AUR)
#    calp -Ss firefox         search repos and the AUR
#    sudo calp -Rns firefox   remove a package and its unneeded dependencies
#    calp -Q                  list installed packages
#
#  Every other pacman option works as usual (calp passes it straight through).
# =============================================================================
set -u

usage() {
  cat <<'EOF'
calp - Calypso package manager

  sudo calp -S <pkg>...     install packages (official repos, then the AUR)
  sudo calp -Syu            update the system (repos + AUR)
  calp -Ss <text>           search repos and the AUR
  calp -Si <pkg>            show package info
  sudo calp -Rns <pkg>...   remove packages and unneeded dependencies
  calp -Q                   list installed packages

Any other pacman option is passed straight through to pacman.
EOF
}

case "${1:-}" in
  ""|-h|--help) usage; exit 0 ;;
  --version)    echo "calp 1.0 (Calypso Linux)"; exit 0 ;;
esac

as_root() { if [[ $EUID -eq 0 ]]; then "$@"; else sudo "$@"; fi; }

# run a command as the normal user (AUR packages must never be built as root)
as_user() {
  if [[ $EUID -ne 0 ]]; then
    "$@"
  elif [[ -n ${SUDO_USER:-} && ${SUDO_USER} != root ]]; then
    sudo -u "$SUDO_USER" -H -- "$@"
  else
    return 126
  fi
}

have_yay() { command -v yay >/dev/null 2>&1; }

no_aur_as_root() {
  echo "calp: AUR packages cannot be built as root." >&2
  echo "      Run it as your normal user:  calp $*" >&2
}

op=$1

# ---- install: calp -S pkg... ------------------------------------------------
if [[ $op =~ ^-S[a-z]*$ && ! $op =~ [sigl] ]]; then
  opts=(); targets=()
  for a in "$@"; do
    case $a in -*) opts+=("$a") ;; *) targets+=("$a") ;; esac
  done

  # no packages given: -Syu, -Sc, -Sy ... (system-wide operation)
  if ((${#targets[@]} == 0)); then
    as_root pacman "$@" || exit $?
    if [[ $op == *u* ]] && have_yay; then
      echo ":: Checking the AUR for updates"
      as_user yay -Sua
      (( $? == 126 )) && echo "   (skipped AUR updates: run 'calp -Syu' as your normal user)"
    fi
    exit 0
  fi

  repo=(); aur=()
  for t in "${targets[@]}"; do
    if pacman -Sp -- "$t" >/dev/null 2>&1; then repo+=("$t"); else aur+=("$t"); fi
  done

  rc=0
  if ((${#repo[@]})); then
    as_root pacman "${opts[@]}" "${repo[@]}" || rc=$?
    if (( rc != 0 )); then
      echo "calp: pacman failed. If it could not download the package, your package" >&2
      echo "      databases may be out of date. Try:  sudo calp -Syu" >&2
      exit $rc
    fi
  fi

  if ((${#aur[@]})); then
    if ! have_yay; then
      echo "calp: not found in the official repos: ${aur[*]} (the AUR helper is not installed)" >&2
      exit 1
    fi
    echo ":: Not in the official repos, trying the AUR: ${aur[*]}"
    yopts=()
    for o in "${opts[@]:1}"; do
      case $o in --needed|--noconfirm|--asdeps|--asexplicit) yopts+=("$o") ;; esac
    done
    as_user yay -S "${yopts[@]}" "${aur[@]}"
    rc=$?
    if (( rc == 126 )); then no_aur_as_root "$@"; exit 1; fi
    exit $rc
  fi
  exit 0
fi

# ---- search / info: calp -Ss text (repos + AUR) -----------------------------
if [[ $op =~ ^-S[a-z]*$ && $op =~ [sigl] ]] && have_yay; then
  if as_user yay "$@"; then exit 0; else rc=$?; (( rc == 126 )) || exit $rc; fi
fi

# ---- everything else goes straight to pacman --------------------------------
if [[ $op =~ ^-[SRUD] && ! $op =~ ^-S[a-z]*[sigl] ]]; then
  exec_root=1
else
  exec_root=0
fi

if (( exec_root )); then
  as_root pacman "$@"
else
  pacman "$@"
fi
CALYPSO_CALP_EOF

  # ---- home skeleton (also used for the live user) -------------------------
  local SK="$A/etc/skel"
  mkdir -p "$SK/.config"
  cat > "$SK/.bashrc" <<'CALYPSO_EOF'
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias ll='ls -lah --color=auto'
alias grep='grep --color=auto'
alias update='sudo calp -Syu'
alias install='sudo calp -S'
alias remove='sudo calp -Rns'
alias search='calp -Ss'

PS1='\[\e[36m\]\u@\h\[\e[0m\] \[\e[34m\]\w\[\e[0m\] \$ '

command -v fastfetch >/dev/null && fastfetch
CALYPSO_EOF
  cat > "$SK/.config/kdeglobals" <<'CALYPSO_EOF'
[KDE]
LookAndFeelPackage=org.kde.breezedark.desktop
CALYPSO_EOF

  mkdir -p "$A/home/liveuser/Desktop"
  cp -a "$SK/." "$A/home/liveuser/"
  cat > "$A/home/liveuser/Desktop/install-calypso.desktop" <<'CALYPSO_EOF'
[Desktop Entry]
Type=Application
Name=Install Calypso
Comment=Install Calypso to your computer
Exec=calypso-install
Icon=system-software-install
Terminal=false
Categories=System;
CALYPSO_EOF
  cat > "$A/home/liveuser/Desktop/install-calypso-terminal.desktop" <<'CALYPSO_EOF'
[Desktop Entry]
Type=Application
Name=Install Calypso (Terminal)
Comment=Run the calypsoinstall terminal installer
Exec=konsole -e sudo calypsoinstall
Icon=utilities-terminal
Terminal=false
Categories=System;
CALYPSO_EOF

  # ==========================================================================
  #   Calamares (graphical installer) configuration
  # ==========================================================================
  local C="$A/etc/calamares"
  local B="$A/usr/share/calamares/branding/calypso"
  mkdir -p "$C/modules" "$B"

  cat > "$C/settings.conf" <<'CALYPSO_EOF'
---
modules-search: [ local ]

instances:
  - id: prep
    module: shellprocess
    config: shellprocess_prep.conf
  - id: post
    module: shellprocess
    config: shellprocess_post.conf

sequence:
  - show:
      - welcome
      - locale
      - keyboard
      - partition
      - users
      - summary
  - exec:
      - partition
      - mount
      - unpackfs
      - machineid
      - fstab
      - locale
      - keyboard
      - localecfg
      - users
      - displaymanager
      - networkcfg
      - hwclock
      - services-systemd
      - shellprocess@prep
      - initcpiocfg
      - initcpio
      - grubcfg
      - bootloader
      - shellprocess@post
      - umount
  - show:
      - finished

branding: calypso
prompt-install: false
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
hide-back-and-next-during-exec: true
quit-at-end: false
CALYPSO_EOF

  cat > "$C/modules/welcome.conf" <<'CALYPSO_EOF'
---
showSupportUrl: false
showKnownIssuesUrl: false
showReleaseNotesUrl: false
requirements:
  requiredStorage: 20
  requiredRam: 2.0
  internetCheckUrl: https://archlinux.org
  check:
    - storage
    - ram
    - power
    - root
  required:
    - storage
    - ram
    - root
CALYPSO_EOF

  cat > "$C/modules/unpackfs.conf" <<'CALYPSO_EOF'
---
unpack:
  - source: "/run/archiso/bootmnt/arch/x86_64/airootfs.sfs"
    sourcefs: "squashfs"
    destination: ""
CALYPSO_EOF

  cat > "$C/modules/partition.conf" <<'CALYPSO_EOF'
---
efiSystemPartition: "/boot/efi"
efiSystemPartitionSize: 512M
userSwapChoices:
  - none
  - small
  - suspend
  - file
initialSwapChoice: small
initialPartitioningChoice: erase
allowManualPartitioning: true
alwaysShowPartitionLabels: true
defaultFileSystemType: "ext4"
availableFileSystemTypes: ["ext4", "btrfs", "xfs"]
CALYPSO_EOF

  cat > "$C/modules/users.conf" <<'CALYPSO_EOF'
---
defaultGroups:
  - users
  - wheel
  - audio
  - video
  - network
  - storage
  - lp
  - optical
  - scanner
sudoersGroup: wheel
setRootPassword: false
doAutologin: false
doReusePassword: true
userShell: /bin/bash
CALYPSO_EOF

  cat > "$C/modules/displaymanager.conf" <<'CALYPSO_EOF'
---
displaymanagers:
  - sddm
basicSetup: false
defaultDesktopEnvironment:
  executable: "startplasma-wayland"
  desktopFile: "plasma"
CALYPSO_EOF

  cat > "$C/modules/bootloader.conf" <<'CALYPSO_EOF'
---
efiBootLoader: "grub"
kernel: "/vmlinuz-linux"
img: "/initramfs-linux.img"
fallback: "/initramfs-linux-fallback.img"
timeout: 5
bootloaderEntryName: "Calypso"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootloaderId: "Calypso"
installEFIFallback: true
CALYPSO_EOF

  cat > "$C/modules/services-systemd.conf" <<'CALYPSO_EOF'
---
units:
  - name: "NetworkManager.service"
    action: "enable"
    mandatory: true
  - name: "sddm.service"
    action: "enable"
    mandatory: true
  - name: "bluetooth.service"
    action: "enable"
    mandatory: false
  - name: "cups.socket"
    action: "enable"
    mandatory: false
  - name: "ufw.service"
    action: "enable"
    mandatory: false
  - name: "power-profiles-daemon.service"
    action: "enable"
    mandatory: false
  - name: "systemd-timesyncd.service"
    action: "enable"
    mandatory: false
  - name: "fstrim.timer"
    action: "enable"
    mandatory: false
  - name: "reflector.timer"
    action: "enable"
    mandatory: false
  - name: "calypso-firstboot.service"
    action: "enable"
    mandatory: false
CALYPSO_EOF

  cat > "$C/modules/shellprocess_prep.conf" <<'CALYPSO_EOF'
---
dontChroot: false
timeout: 120
script:
  - "/usr/local/bin/calypso-pre-initcpio"
CALYPSO_EOF

  cat > "$C/modules/shellprocess_post.conf" <<'CALYPSO_EOF'
---
dontChroot: false
timeout: 300
script:
  - "/usr/local/bin/calypso-post-install"
CALYPSO_EOF

  # Scripts that run inside the target system -------------------------------
  cat > "$A/usr/local/bin/calypso-pre-initcpio" <<'CALYPSO_EOF'
#!/bin/bash
# The live ISO uses archiso initramfs hooks. Put the standard ones back
# before Calamares builds the real initramfs.
rm -f /etc/mkinitcpio.conf.d/archiso.conf
cat > /etc/mkinitcpio.d/linux.preset <<'EOF'
# mkinitcpio preset file for the 'linux' package
ALL_config="/etc/mkinitcpio.conf"
ALL_kver="/boot/vmlinuz-linux"
PRESETS=('default' 'fallback')
default_image="/boot/initramfs-linux.img"
fallback_image="/boot/initramfs-linux-fallback.img"
fallback_options="-S autodetect"
EOF
exit 0
CALYPSO_EOF

  cat > "$A/usr/local/bin/calypso-post-install" <<'CALYPSO_EOF'
#!/bin/bash
# Strip live-session leftovers from the freshly installed system.
systemctl disable pacman-init.service choose-mirror.service 2>/dev/null
rm -f /etc/systemd/system/pacman-init.service /etc/systemd/system/choose-mirror.service
rm -rf /etc/systemd/system/getty@tty1.service.d
rm -f  /etc/sddm.conf.d/autologin.conf
rm -f  /etc/sudoers.d/10-liveuser
rm -f  /root/.automated_script.sh /root/.zlogin
rm -f  /usr/local/bin/calypso-install /usr/local/bin/calypsoinstall
sed -i '/calypsoinstall/d' /etc/motd 2>/dev/null
rm -f  /etc/calamares/settings.conf
userdel -rf liveuser 2>/dev/null
sed -i '/^liveuser/d' /etc/group /etc/gshadow 2>/dev/null
systemctl set-default graphical.target
# fresh pacman keyring for the installed system
pacman-key --init
pacman-key --populate archlinux
exit 0
CALYPSO_EOF

  # Calamares branding ------------------------------------------------------
  cat > "$B/logo.svg" <<'CALYPSO_EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">
  <circle cx="128" cy="128" r="120" fill="#0B1E2D"/>
  <path d="M32 80 L72 80 L96 32 L120 80 L136 80 L160 32 L184 80 L224 80 L200 128 L224 176 L184 176 L160 224 L136 176 L120 176 L96 224 L72 176 L32 176 L56 128 Z" fill="none" stroke="#00E5FF" stroke-width="7" stroke-linejoin="round"/>
  <path d="M80 128 Q128 56.0 176 128 Q128 200.0 80 128 Z" fill="none" stroke="#2962FF" stroke-width="6" stroke-linejoin="round"/>
  <path d="M56 128 L80 128 M176 128 L200 128" stroke="#2962FF" stroke-width="6" stroke-linecap="round"/>
  <polygon points="128,100.8 144,128 128,155.2 112,128" fill="#00E5FF"/>
</svg>
CALYPSO_EOF
  cp "$B/logo.svg" "$B/welcome.svg"

  cat > "$B/branding.desc" <<'CALYPSO_EOF'
---
componentName: calypso
welcomeStyleCalamares: true
welcomeExpandingLogo: true
windowExpanding: normal
windowSize: 900px,600px
windowPlacement: center

strings:
  productName:         Calypso
  shortProductName:    Calypso
  version:             rolling
  shortVersion:        rolling
  versionedName:       Calypso Linux
  shortVersionedName:  Calypso
  bootloaderEntryName: Calypso
  productUrl:          https://github.com/calypso-linux
  supportUrl:          https://github.com/calypso-linux
  knownIssuesUrl:      https://github.com/calypso-linux
  releaseNotesUrl:     https://github.com/calypso-linux

images:
  productLogo:    "logo.svg"
  productIcon:    "logo.svg"
  productWelcome: "welcome.svg"

style:
  sidebarBackground:    "#0B1E2D"
  sidebarText:          "#E6F7FA"
  sidebarTextSelect:    "#00C8DC"
  sidebarTextHighlight: "#0E3A52"

slideshow:    "show.qml"
slideshowAPI: 2
CALYPSO_EOF

  cat > "$B/show.qml" <<'CALYPSO_EOF'
import QtQuick 2.0;
import calamares.slideshow 1.0;

Presentation {
    id: presentation

    Slide {
        Text {
            anchors.centerIn: parent
            text: "Welcome to Calypso\nSmooth sailing on Arch."
            horizontalAlignment: Text.AlignHCenter
            color: "#00C8DC"
            font.pixelSize: 28
        }
    }
    Slide {
        Text {
            anchors.centerIn: parent
            text: "Install anything with calp (repos + AUR).\nTry:  sudo calp -S <package>"
            horizontalAlignment: Text.AlignHCenter
            color: "#2962FF"
            font.pixelSize: 24
        }
    }
}
CALYPSO_EOF

  say "Profile ready at $PROFILE"
}

# ----------------------------------------------------------------------------
build_iso() {
  say "Building ISO (this takes a while)"
  mkdir -p "$OUT"
  sudo env SNAP_PAC_SKIP=y mkarchiso -v -w "$WORK/tmp" -o "$OUT" "$PROFILE"
  echo
  echo "${c_blue}Done!${c_off} ISO is in: $OUT"
  ls -lh "$OUT"/*.iso
  echo "Boot it, open a terminal (or tty1) and run:  calypsoinstall"
  echo "Test it:  qemu-system-x86_64 -enable-kvm -m 4G -cdrom $OUT/calypso-*.iso -boot d"
  echo "Flash it: sudo dd if=$OUT/calypso-*.iso of=/dev/sdX bs=4M status=progress oflag=sync"
}

# ----------------------------------------------------------------------------
if (( PROFILE_ONLY )); then
  make_profile
  exit 0
fi

check_deps
(( SKIP_AUR )) || build_aur
make_profile
build_iso
