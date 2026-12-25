#!/bin/bash
# Vistrix OS Plus 1.0 - crea la ISO (Debian live-build). Uso: bash build.sh amd64|i386
set -euo pipefail
ARCH="${1:-amd64}"
case "$ARCH" in
  amd64) SUITE=trixie;   FLAVOUR=amd64 ;;
  i386)  SUITE=bookworm; FLAVOUR=686-pae ;;
  *) echo "Uso: bash build.sh amd64|i386"; exit 1 ;;
esac
ROOT="$PWD"; WORK="${WORK:-/tmp/vistrix-$ARCH}"
export DEBIAN_FRONTEND=noninteractive
apt_retry() {
  for attempt in 1 2 3; do
    apt-get -o Acquire::Retries=5 "$@" && return 0
    apt-get -f install -y || true
    apt-get clean
  done
  return 1
}
apt_retry update
apt_retry install -y live-build ca-certificates python3 python3-pil rsync xorriso
rm -rf "$WORK"; mkdir -p "$WORK" "$ROOT/out"; cd "$WORK"

lb config --mode debian --distribution "$SUITE" --architectures "$ARCH" \
  --linux-flavours "$FLAVOUR" \
  --archive-areas "main contrib non-free non-free-firmware" \
  --binary-images iso-hybrid --debian-installer none \
  --apt-recommends true --firmware-chroot false \
  --iso-volume VISTRIXPLUS --iso-application "Vistrix OS Plus" \
  --bootappend-live "boot=live components quiet splash locales=it_IT.UTF-8 keyboard-layouts=it timezone=Europe/Rome username=vistrix hostname=vistrix"

mkdir -p config/package-lists config/hooks/normal config/archives
INC=config/includes.chroot
mkdir -p $INC/usr/local/bin $INC/usr/share/applications $INC/usr/share/vistrix $INC/etc/xdg/autostart

# ---- Kernel nuovo per i portatili recenti (solo 64 bit) ----
if [ "$ARCH" = amd64 ]; then
  echo "deb http://deb.debian.org/debian trixie-backports main contrib non-free non-free-firmware" \
    > config/archives/vistrix.list.chroot
  cat > config/archives/vistrix.pref.chroot <<'EOF'
Package: linux-image-* linux-base linux-binary-* linux-modules-* firmware-*
Pin: release n=trixie-backports
Pin-Priority: 900
EOF
fi

# ---- Programmi ----
cat > config/package-lists/vistrix.list.chroot <<'EOF'
sudo
user-setup
locales
console-setup
xorg
xserver-xorg-video-all
xserver-xorg-input-all
x11-xserver-utils
xfce4
xfce4-terminal
xfce4-whiskermenu-plugin
xfce4-pulseaudio-plugin
xfce4-power-manager
xfce4-notifyd
thunar-archive-plugin
lightdm
lightdm-gtk-greeter
network-manager
network-manager-gnome
wpasupplicant
pipewire-audio
pavucontrol
blueman
chromium
chromium-l10n
mousepad
galculator
ristretto
file-roller
evince
synaptic
papirus-icon-theme
arc-theme
fonts-noto-core
python3-gi
gir1.2-gtk-3.0
python3-pil
zenity
calamares
calamares-settings-debian
EOF

# Pacchetti del bootloader tenuti dentro la ISO per installare anche senza rete
if [ "$ARCH" = amd64 ]; then
  printf '%s\n' grub-efi-amd64 grub-efi-amd64-signed shim-signed efibootmgr mokutil keyutils \
    > config/package-lists/pool.list.binary
else
  printf '%s\n' grub-pc efibootmgr keyutils > config/package-lists/pool.list.binary
fi

# ---- Apertura dei file .exe / .msi ----
cat > $INC/usr/local/bin/vistrix-exe <<'EOF'
#!/bin/sh
[ -n "$1" ] || exec zenity --info --text="Fai doppio clic su un file .exe per aprirlo."
cd "$(dirname "$1")" || exit 1
case "$1" in
  *.[mM][sS][iI]) wine msiexec /i "$1" ;;
  *) wine "$1" ;;
esac || zenity --warning --width=360 --text="Questo programma Windows non è partito o si è chiuso con un errore. Non tutti i file .exe sono compatibili."
EOF
cat > $INC/usr/share/applications/vistrix-exe.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Programma Windows
Exec=vistrix-exe %f
Icon=wine
NoDisplay=true
MimeType=application/x-ms-dos-executable;application/x-msdownload;application/x-msdos-program;application/vnd.microsoft.portable-executable;application/x-msi;application/x-ole-storage;
EOF
{ echo "[Default Applications]"
  for m in x-ms-dos-executable x-msdownload x-msdos-program vnd.microsoft.portable-executable x-msi; do
    echo "application/$m=vistrix-exe.desktop"
  done; } > $INC/etc/xdg/mimeapps.list

# ---- Installer ----
cat > $INC/usr/local/bin/vistrix-setup <<'EOF'
#!/bin/sh
grep -q 'boot=live' /proc/cmdline || exec zenity --info --text="Vistrix OS Plus è già installato su questo computer."
xhost +si:localuser:root >/dev/null 2>&1
exec sudo -E calamares
EOF

# ---- Icone / applicazioni Vistrix ----
app() { # file nome comando icona
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nIcon=%s\nTerminal=false\nCategories=System;\n' \
    "$2" "$3" "$4" > "$INC/usr/share/applications/vistrix-$1.desktop"
}
app pc       "Questo PC"      "thunar computer:///"    computer
app setup    "Vistrix Setup"  "vistrix-setup"          system-software-install
app term     "Terminale"      "xfce4-terminal"         utilities-terminal
app browser  "Browser"        "chromium"               web-browser
app store    "Vistrix Store"  "synaptic-pkexec"        system-software-center
app note     "Note"           "mousepad"               accessories-text-editor
app calc     "Calcolatrice"   "galculator"             accessories-calculator
app settings "Impostazioni"   "xfce4-settings-manager" preferences-system
app info     "Vistrix OS Plus Informazioni" "zenity --info --title=Vistrix --width=340 --text=\"Vistrix OS Plus 1.0\\\\nNebula - base Debian\"" help-about
app ubuntu   "Ubuntu - Sito ufficiale"  "xdg-open https://ubuntu.com" web-browser
app lubuntu  "Lubuntu - Sito ufficiale" "xdg-open https://lubuntu.me" web-browser

# ---- Aspetto stile Chrome OS ----
SKEL=$INC/etc/skel
XF=$SKEL/.config/xfce4/xfconf/xfce-perchannel-xml
mkdir -p $XF $SKEL/Desktop $SKEL/.config/gtk-3.0
for a in pc setup term browser store note info ubuntu lubuntu; do
  cp $INC/usr/share/applications/vistrix-$a.desktop $SKEL/Desktop/
done

# Menu Start: Debian 12 (32 bit) legge l'icona V da questo file
mkdir -p $SKEL/.config/xfce4/panel
cat > $SKEL/.config/xfce4/panel/whiskermenu-1.rc <<'EOF'
button-icon=/usr/share/vistrix/logo.png
button-title=Vistrix
show-button-title=false
show-button-icon=true
EOF

# Dock: un lanciatore per ogni app
i=3
for a in pc term browser store setup note calc settings; do
  mkdir -p $SKEL/.config/xfce4/panel/launcher-$i
  cp $INC/usr/share/applications/vistrix-$a.desktop $SKEL/.config/xfce4/panel/launcher-$i/
  i=$((i+1))
done

python3 - "$XF/xfce4-panel.xml" <<'EOF'
import sys
apps = ["pc","term","browser","store","setup","note","calc","settings"]
def p(n, t, v): return f'<property name="{n}" type="{t}" value="{v}"/>'
def arr(n, items):
    return f'<property name="{n}" type="array">' + "".join(f'<value type="{t}" value="{v}"/>' for t, v in items) + '</property>'
def panel(n, pos, ids):
    return (f'<property name="panel-{n}" type="empty">' + p("position","string",pos) + p("position-locked","bool","true")
            + p("length","uint","1") + p("size","uint","50") + p("icon-size","uint","28")
            + p("background-style","uint","1")
            + arr("background-rgba", [("double","0.04"),("double","0.06"),("double","0.17"),("double","0.88")])
            + arr("plugin-ids", [("int",i) for i in ids]) + '</property>')
def plug(i, kind, props=""):
    return f'<property name="plugin-{i}" type="string" value="{kind}">{props}</property>'
dock = [1,2] + list(range(3,11)) + [11,12]
tray = [13,14,15,16]
plugins = plug(1,"whiskermenu", p("button-icon","string","/usr/share/vistrix/logo.png") + p("show-button-title","bool","false"))
plugins += plug(2,"separator")
for i, a in enumerate(apps, 3):
    plugins += plug(i,"launcher", arr("items",[("string",f"vistrix-{a}.desktop")]))
plugins += plug(11,"separator")
plugins += plug(12,"tasklist", p("show-labels","bool","false") + p("flat-buttons","bool","true"))
plugins += plug(13,"systray") + plug(14,"pulseaudio", p("enable-keyboard-shortcuts","bool","true")) + plug(15,"power-manager-plugin")
plugins += plug(16,"clock", p("mode","uint","2") + p("digital-layout","uint","0")
                + p("digital-time-format","string","%H:%M") + p("digital-date-format","string","%d/%m/%Y"))
xml = ('<?xml version="1.0" encoding="UTF-8"?>\n<channel name="xfce4-panel" version="1.0">'
       + p("configver","int","2") + arr("panels",[("int",1),("int",2)]).replace('<property name="panels" type="array">','<property name="panels" type="array">')
       )
body = arr("panels",[("int",1),("int",2)])[:-len('</property>')] + panel(1,"p=10;x=0;y=0",dock) + panel(2,"p=4;x=0;y=0",tray) + '</property>'
xml = ('<?xml version="1.0" encoding="UTF-8"?>\n<channel name="xfce4-panel" version="1.0">'
       + p("configver","int","2") + body + '<property name="plugins" type="empty">' + plugins + '</property></channel>\n')
open(sys.argv[1],"w").write(xml)
EOF

cat > $XF/xsettings.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Arc-Dark"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Noto Sans 10"/>
  </property>
</channel>
EOF
cat > $XF/xfwm4.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Arc-Dark"/>
    <property name="button_layout" type="string" value="O|HMC"/>
    <property name="title_alignment" type="string" value="center"/>
    <property name="use_compositing" type="bool" value="true"/>
    <property name="workspace_count" type="int" value="2"/>
  </property>
</channel>
EOF

cat > $XF/xfce4-desktop.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="desktop-icons" type="empty">
    <property name="file-icons" type="empty">
      <property name="show-home" type="bool" value="false"/>
      <property name="show-filesystem" type="bool" value="false"/>
      <property name="show-trash" type="bool" value="false"/>
    </property>
  </property>
</channel>
EOF

# Widget orologio in alto a destra
cat > $INC/usr/local/bin/vistrix-widget <<'EOF'
#!/usr/bin/python3
import subprocess, time, gi
gi.require_version("Gtk", "3.0"); gi.require_version("Gdk", "3.0")
from gi.repository import Gtk, Gdk, GLib

DAYS = "Lunedì Martedì Mercoledì Giovedì Venerdì Sabato Domenica".split()
MONTHS = "Gennaio Febbraio Marzo Aprile Maggio Giugno Luglio Agosto Settembre Ottobre Novembre Dicembre".split()
css = Gtk.CssProvider()
css.load_from_data(b"""
window { background: transparent; }
#card { background: rgba(10,15,44,0.88); border: 1px solid #27305c; border-radius: 20px; padding: 22px; }
#time { font-size: 42px; font-weight: bold; color: #f2f6ff; }
#date, #tag { color: #9aa6cc; }
button { background: #00e5e0; color: #04102a; border: none; border-radius: 10px; padding: 10px; font-weight: bold; }
""")
screen = Gdk.Screen.get_default()
Gtk.StyleContext.add_provider_for_screen(screen, css, 800)
win = Gtk.Window(decorated=False, skip_taskbar_hint=True, skip_pager_hint=True)
if screen.get_rgba_visual(): win.set_visual(screen.get_rgba_visual())
win.set_keep_below(True); win.stick(); win.set_accept_focus(False)
box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, name="card")
clock, date = Gtk.Label(name="time", xalign=0), Gtk.Label(name="date", xalign=0)
button = Gtk.Button(label="Esplora Vistrix OS Plus")
button.connect("clicked", lambda *_: subprocess.Popen(["thunar"]))
tag = Gtk.Label(label="Il tuo spazio. Una nuova prospettiva.", name="tag", xalign=0)
for w in (clock, date, button, tag): box.pack_start(w, False, False, 0)
win.add(box)

def tick():
    t = time.localtime()
    clock.set_text(time.strftime("%H:%M", t))
    date.set_text(f"{DAYS[t.tm_wday]} {t.tm_mday} {MONTHS[t.tm_mon-1]}")
    return True
tick(); GLib.timeout_add_seconds(5, tick)
win.show_all()
mon = screen.get_display().get_primary_monitor() or screen.get_display().get_monitor(0)
g = mon.get_geometry()
win.move(g.x + g.width - win.get_size()[0] - 24, g.y + 24)
win.connect("destroy", Gtk.main_quit)
Gtk.main()
EOF

# Primo avvio: sfondo su ogni schermo e icone del desktop attendibili
cat > $INC/usr/local/bin/vistrix-session <<'EOF'
#!/bin/sh
grep -q 'boot=live' /proc/cmdline || rm -f "$HOME/Desktop/vistrix-setup.desktop"
sleep 3
for f in "$HOME"/Desktop/*.desktop; do
  [ -f "$f" ] || continue
  chmod +x "$f"
  gio set -t string "$f" metadata::xfce-exe-checksum "$(sha256sum "$f" | cut -d' ' -f1)" 2>/dev/null
done
if [ ! -f "$HOME/.config/vistrix-ok" ]; then
  for m in $(xrandr | awk '/ connected/{print $1}'); do
    for w in 0 1; do
      p="/backdrop/screen0/monitor$m/workspace$w"
      xfconf-query -c xfce4-desktop -p "$p/last-image" --create -t string -s /usr/share/vistrix/wallpaper.png
      xfconf-query -c xfce4-desktop -p "$p/image-style" --create -t int -s 5
    done
  done
  touch "$HOME/.config/vistrix-ok"
fi
xfdesktop --reload
EOF
for n in session widget; do
  printf '[Desktop Entry]\nType=Application\nName=Vistrix %s\nExec=vistrix-%s\nOnlyShowIn=XFCE;\n' $n $n \
    > $INC/etc/xdg/autostart/vistrix-$n.desktop
done

# Grafica: sfondo e logo generati durante la build
cat > $INC/usr/share/vistrix/art.py <<'EOF'
import math, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops
out = sys.argv[1]; random.seed(7)
W, H = 1920, 1080
img = Image.new("RGB", (W, H), (1, 2, 16))
def layer(n, width, blur, colors):
    global img
    l = Image.new("RGB", (W, H)); d = ImageDraw.Draw(l)
    for _ in range(n):
        base = random.choice([150, 330, 620, 720, 930]) + random.uniform(-70, 70)
        amp, ph, c = random.uniform(70, 190), random.uniform(-.35, .35), random.choice(colors)
        pts = [(x, base + amp*math.sin(x/430 + ph + base/240) - .12*x) for x in range(-20, W+40, 20)]
        d.line(pts, fill=c, width=random.randint(*width), joint="curve")
    img = ImageChops.screen(img, l.filter(ImageFilter.GaussianBlur(blur)))
layer(26, (14, 40), 26, [(0, 20, 170), (10, 40, 210), (0, 0, 120)])
layer(34, (3, 10), 5, [(0, 60, 255), (20, 30, 220), (0, 120, 255)])
layer(22, (1, 3), 1, [(0, 229, 255), (60, 120, 255), (130, 190, 255)])
img.save(out + "/wallpaper.png")

def hexlogo(size):
    s = size*4
    im = Image.new("RGBA", (s, s)); d = ImageDraw.Draw(im)
    hexa = [(s/2 + s*.46*math.sin(a*math.pi/3), s/2 - s*.46*math.cos(a*math.pi/3)) for a in range(6)]
    d.polygon(hexa, fill=(8, 14, 46, 255))
    d.line(hexa + hexa[:2], fill=(0, 229, 224, 255), width=s//18, joint="curve")
    d.line([(s*.30, s*.32), (s*.50, s*.70), (s*.70, s*.32)], fill=(236, 240, 255, 255), width=s//11, joint="curve")
    return im.resize((size, size), Image.LANCZOS)
hexlogo(256).save(out + "/logo.png")
welcome = Image.open(out + "/wallpaper.png").resize((640, 360)).convert("RGBA")
welcome.alpha_composite(hexlogo(180), (230, 90))
welcome.save(out + "/welcome.png")
EOF

# Installer personalizzato
BR=$INC/etc/calamares/branding/vistrix
mkdir -p $BR
cat > $BR/branding.desc <<'EOF'
---
componentName: vistrix
welcomeStyleCalamares: true
welcomeExpandingLogo: true
strings:
  productName: Vistrix OS Plus
  shortProductName: Vistrix
  version: "1.0"
  shortVersion: "1.0"
  versionedName: Vistrix OS Plus 1.0
  shortVersionedName: Vistrix 1.0
  # deve restare "debian": serve al Secure Boot
  bootloaderEntryName: debian
  productUrl: https://www.debian.org
  supportUrl: https://www.debian.org/support
  knownIssuesUrl: https://www.debian.org/releases/
  releaseNotesUrl: https://www.debian.org/releases/
images:
  productLogo: logo.png
  productIcon: logo.png
  productWelcome: welcome.png
slideshow: show.qml
slideshowAPI: 2
style:
  SidebarBackground: "#060a24"
  SidebarText: "#e8f0ff"
  SidebarTextCurrent: "#04102a"
  SidebarBackgroundCurrent: "#00e5e0"
EOF
cat > $BR/show.qml <<'EOF'
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    id: presentation
    function onActivate() {}
    function onLeave() {}
    Slide {
        Rectangle { anchors.fill: parent; color: "#060a24" }
        Text {
            anchors.centerIn: parent
            color: "#00e5e0"; font.pixelSize: 26; horizontalAlignment: Text.AlignHCenter
            text: "Vistrix OS Plus\nInstallazione in corso..."
        }
    }
}
EOF

# ---- Hook finale dentro il sistema ----
cat > config/hooks/normal/0500-vistrix.hook.chroot <<'EOF'
#!/bin/sh
set -e
export DEBIAN_FRONTEND=noninteractive
ARCH=$(dpkg --print-architecture)
. /usr/lib/os-release
apt_try() {
  for attempt in 1 2 3; do
    apt-get -o Acquire::Retries=5 "$@" && return 0
    apt-get -f install -y || true
    apt-get clean
  done
  return 1
}
opt() { for p in "$@"; do apt_try install -y "$p" || echo "AVVISO: $p non installato"; done; }

[ "$ARCH" = amd64 ] && dpkg --add-architecture i386
apt_try update
# Wine (programmi Windows a 64 e 32 bit)
if [ "$ARCH" = amd64 ]; then
  apt_try install -y wine wine64 wine32:i386
else
  apt_try install -y wine wine32
fi

# Driver e firmware (se uno manca, la build continua)
opt firmware-linux firmware-linux-nonfree firmware-misc-nonfree firmware-iwlwifi firmware-realtek \
    firmware-atheros firmware-brcm80211 firmware-libertas firmware-ralink firmware-amd-graphics \
    firmware-intel-sound firmware-sof-signed intel-microcode amd64-microcode \
    b43-fwcutter firmware-b43-installer zram-tools winetricks
if [ "$ARCH" = amd64 ]; then
  opt firmware-intel-graphics firmware-intel-misc firmware-nvidia-graphics firmware-mediatek firmware-cirrus
fi
[ -f /etc/default/zramswap ] && printf 'PERCENT=50\nALGO=lz4\n' >> /etc/default/zramswap

python3 /usr/share/vistrix/art.py /usr/share/vistrix
cp /usr/share/vistrix/logo.png /usr/share/vistrix/welcome.png /etc/calamares/branding/vistrix/
sed -i 's/^branding:.*/branding: vistrix/' /etc/calamares/settings.conf
grep -q '^branding: vistrix' /etc/calamares/settings.conf

sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="Vistrix OS Plus 1.0"/' /usr/lib/os-release

printf '\n[greeter]\nbackground=/usr/share/vistrix/wallpaper.png\ntheme-name=Arc-Dark\nicon-theme-name=Papirus-Dark\n' \
  >> /etc/lightdm/lightdm-gtk-greeter.conf

# nasconde l'icona "Install Debian" originale
f=/usr/share/applications/install-debian.desktop
[ -f "$f" ] && echo "NoDisplay=true" >> "$f"
rm -f /etc/skel/Desktop/install-debian.desktop
exit 0
EOF
chmod +x config/hooks/normal/*.chroot $INC/usr/local/bin/*

mkdir -p "$ROOT/out"
build_iso() {
  lb build 2>&1 | tee -a "$ROOT/out/build.log"
}
if ! build_iso; then
  echo "Prima build non riuscita: pulizia e nuovo tentativo completo..."
  lb clean --purge || true
  build_iso
fi
iso=$(ls ./*.iso | head -n1)
cp "$iso" "$ROOT/out/vistrix-os-plus-1.0-$ARCH.iso"
cd "$ROOT/out" && sha256sum ./*.iso > SHA256SUMS
