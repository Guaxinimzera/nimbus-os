#!/usr/bin/env bash
# =====================================================================
#  NIMBUS OS — construtor da ISO
#  Gera  saida/nimbus-os-1.0-amd64.iso : um sistema completo e independente
#  (boot próprio, modo Live, instalador, Chrome, tema estilo macOS).
#
#  Onde rodar:
#   • GitHub Actions (recomendado — veja .github/workflows/construir-iso.yml)
#   • Qualquer Linux com Docker:   sudo bash construir-iso.sh
#   • Debian 13 direto:            sudo bash construir-iso.sh
#  Opcional:  COR=Light sudo -E bash construir-iso.sh   (tema claro)
# =====================================================================
set -euo pipefail
VERSAO="1.0"; CODINOME="Aurora"; COR="${COR:-Dark}"
AQUI="$(cd "$(dirname "$0")" && pwd)"; NOME_SCRIPT="$(basename "$0")"
msg()  { echo -e "\n\e[1;38;5;39m☁  $*\e[0m"; }
erro() { echo -e "\e[1;31m✖ $*\e[0m" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || erro "Rode com sudo: sudo bash $NOME_SCRIPT"
. /etc/os-release

# ---------- fora do Debian 13? roda dentro de um contêiner Debian 13 ----------
if [ "${ID:-}" != "debian" ] || [ "${VERSION_CODENAME:-}" != "trixie" ]; then
  msg "Este sistema não é Debian 13 — usando Docker para construir"
  if ! command -v docker >/dev/null; then
    command -v apt-get >/dev/null || erro "Instale o Docker e rode de novo."
    apt-get update && apt-get install -y docker.io
  fi
  exec docker run --rm --privileged -e COR="$COR" -v "$AQUI:/nimbus" -w /nimbus \
       debian:trixie bash "/nimbus/$NOME_SCRIPT"
fi

msg "Instalando ferramentas de construção"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y live-build debootstrap squashfs-tools xorriso rsync \
                   imagemagick librsvg2-bin fonts-inter fonts-dejavu-core ca-certificates
IM="$(command -v magick || command -v convert)"
if command -v magick >/dev/null; then IDENT=(magick identify); else IDENT=(identify); fi

B=/tmp/nimbus-build; rm -rf "$B"; mkdir -p "$B"; cd "$B"
TMPD="$B/.assets"; mkdir -p "$TMPD"

# ---------------------------------------------------------------------
msg "Configurando o live-build (base Debian 13)"
EXTRA=()
AJUDA="$(lb config --help 2>&1 || true)"
tem() { grep -q -- "$1" <<<"$AJUDA"; }
tem "--firmware-chroot"                  && EXTRA+=(--firmware-chroot false --firmware-binary false)
tem "--chroot-squashfs-compression-type" && EXTRA+=(--chroot-squashfs-compression-type xz)
tem "--memtest"                          && EXTRA+=(--memtest none)

lb config \
  --mode debian --system live \
  -d trixie -a amd64 -b iso-hybrid \
  --archive-areas "main contrib non-free non-free-firmware" \
  --debian-installer none \
  --apt-recommends true \
  --image-name nimbus-os \
  --iso-application "Nimbus OS" \
  --iso-publisher "Nimbus OS" \
  --iso-volume "NIMBUS_OS_${VERSAO//./_}" \
  --bootappend-live "boot=live components quiet splash locales=pt_BR.UTF-8 keyboard-layouts=br timezone=America/Sao_Paulo username=nimbus user-fullname=Nimbus hostname=nimbus" \
  "${EXTRA[@]}"

mkdir -p config/package-lists config/hooks/normal config/includes.chroot/etc/nimbus

cat > config/package-lists/nimbus.list.chroot <<'EOF'
live-boot
live-config
live-config-systemd
systemd-sysv
sudo
locales
console-setup
keyboard-configuration
xorg
xfce4
xfce4-terminal
thunar
lightdm
lightdm-gtk-greeter
network-manager
network-manager-gnome
pipewire-audio
wireplumber
plymouth
plymouth-themes
calamares
calamares-settings-debian
wget
git
ca-certificates
sassc
libglib2.0-dev-bin
libxml2-utils
dbus-x11
x11-xserver-utils
xdg-utils
python3-gi
gir1.2-gtk-3.0
libnotify-bin
fonts-dejavu
EOF

cat > config/includes.chroot/etc/nimbus/build.conf <<EOF
COR="$COR"
VERSAO="$VERSAO"
CODINOME="$CODINOME"
EOF

# ---------------------------------------------------------------------
msg "Desenhando a identidade visual (logo, papéis de parede, telas de boot)"
INC=config/includes.chroot; N="$INC/usr/share/nimbus"
mkdir -p "$N" "$INC/usr/share/backgrounds/nimbus"
NUVEM='<circle cx="23" cy="37" r="12"/><circle cx="37" cy="28" r="15"/><circle cx="48" cy="40" r="9"/><rect x="11" y="37" width="46" height="12" rx="6"/>'

cat > "$N/nimbus-logo.svg" <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><g fill="#ffffff">$NUVEM</g></svg>
EOF
cat > "$N/nimbus-badge.svg" <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
 <defs>
  <linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5e5ce6"/><stop offset=".55" stop-color="#0a84ff"/><stop offset="1" stop-color="#64d2ff"/></linearGradient>
  <linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".35"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>
 </defs>
 <rect x="6" y="6" width="116" height="116" rx="28" fill="url(#g)"/>
 <rect x="6" y="6" width="116" height="116" rx="28" fill="url(#b)"/>
 <g fill="#fff" transform="translate(18 14) scale(1.45)">$NUVEM</g>
</svg>
EOF
cat > "$TMPD/marca.svg" <<EOF
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 520 120" width="520" height="120">
 <g fill="#fff" transform="translate(0 -10) scale(1.9)">$NUVEM</g>
 <text x="140" y="82" font-family="Inter, DejaVu Sans, sans-serif" font-size="68" font-weight="700" fill="#fff" letter-spacing="-1">Nimbus OS</text>
</svg>
EOF
rsvg-convert -w 256 "$N/nimbus-badge.svg" -o "$N/nimbus-badge.png"
rsvg-convert -w 420 "$TMPD/marca.svg"     -o "$N/nimbus-marca.png"

fundo() { # largura altura escuro|claro saida
  local w=$1 h=$2 o=$4
  if [ "$3" = escuro ]; then
    "$IM" -size "${w}x${h}" xc: -sparse-color Shepards \
      "0,0 #0b1440  $w,0 #4a1f7a  0,$h #0e5fa8  $w,$h #ef7f5a  $((w*58/100)),$((h*53/100)) #24134f  $((w*27/100)),$((h*35/100)) #1b2f86" \
      -blur "0x$((w/100+2))" "$o"
  else
    "$IM" -size "${w}x${h}" xc: -sparse-color Shepards \
      "0,0 #c9d8ff  $w,0 #f3c7e6  0,$h #9fd3ff  $w,$h #ffd6a8  $((w*55/100)),$((h/2)) #e9e4ff" \
      -blur "0x$((w/100+2))" "$o"
  fi
}
fundo 2560 1440 escuro "$INC/usr/share/backgrounds/nimbus/aurora-escuro.jpg"
fundo 2560 1440 claro  "$INC/usr/share/backgrounds/nimbus/aurora-claro.jpg"

splash() { # largura altura saida  — fundo + logo no topo
  local w=$1 h=$2 o=$3
  fundo "$w" "$h" escuro "$TMPD/bg.png"
  rsvg-convert -w "$((w*34/100))" "$TMPD/marca.svg" -o "$TMPD/m.png"
  "$IM" "$TMPD/bg.png" "$TMPD/m.png" -gravity north -geometry "+0+$((h*9/100))" -composite "$o"
}

# Plymouth (animação de boot): marca sob o spinner
cp "$N/nimbus-marca.png" "$N/plymouth-marca.png"

# Menus de boot da ISO (BIOS e UEFI)
cp -r /usr/share/live/build/bootloaders config/
find config/bootloaders -name 'splash.png' | while read -r f; do
  d="$("${IDENT[@]}" -format '%w %h' "$f" 2>/dev/null || echo '640 480')"
  splash ${d% *} ${d#* } "$f"
done
splash 640 480 "$TMPD/splash640.png"
find config/bootloaders -name 'splash.svg.in' | while read -r f; do
  printf '<svg xmlns="http://www.w3.org/2000/svg" width="640" height="480"><image width="640" height="480" href="data:image/png;base64,%s"/></svg>\n' \
    "$(base64 -w0 "$TMPD/splash640.png")" > "$f"
done
grep -rlI -e "Live system" -e "Debian GNU/Linux" config/bootloaders 2>/dev/null | while read -r f; do
  sed -i -e 's/Live system/Nimbus OS/g' -e 's#Debian GNU/Linux#Nimbus OS#g' "$f"
done

# ---------------------------------------------------------------------
msg "Escrevendo o gancho que monta o sistema por dentro"
cat > config/hooks/normal/9000-nimbus.hook.chroot <<'HOOK'
#!/bin/bash
# Roda DENTRO do sistema sendo construído.
set -u
export DEBIAN_FRONTEND=noninteractive
. /etc/nimbus/build.conf
log() { echo "[nimbus] $*"; }

# ---------- apps padrão (tolerante: se um pacote faltar, segue) ----------
EXTRAS=(xfce4-whiskermenu-plugin xfce4-pulseaudio-plugin xfce4-screenshooter xfce4-notifyd
  xfce4-power-manager xfce4-taskmanager plank rofi thunar-archive-plugin thunar-volman file-roller
  gvfs gvfs-backends gnome-system-monitor gnome-calculator mousepad ristretto vlc pavucontrol
  fonts-inter fonts-noto-color-emoji gtk2-engines-murrine gnome-themes-extra
  spice-vdagent open-vm-tools-desktop qemu-guest-agent)
apt-get update
apt-get install -y "${EXTRAS[@]}" || for p in "${EXTRAS[@]}"; do apt-get install -y "$p" || log "pulei $p"; done

# ---------- Google Chrome ----------
if wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
   && apt-get install -y /tmp/chrome.deb; then log "Chrome instalado"
else log "Chrome falhou — instalando Chromium"; apt-get install -y chromium || true; fi
rm -f /tmp/chrome.deb
CHROME_DESKTOP=""
for f in google-chrome.desktop chromium.desktop; do [ -f "/usr/share/applications/$f" ] && { CHROME_DESKTOP=$f; break; }; done

# ---------- temas WhiteSur ----------
apt-get install -y xz-utils >/dev/null 2>&1 || true
for repo in WhiteSur-gtk-theme WhiteSur-icon-theme WhiteSur-cursors; do
  if git clone -q --depth=1 "https://github.com/vinceliuice/$repo.git" "/tmp/$repo"; then
    if ( cd "/tmp/$repo" && ./install.sh </dev/null >"/tmp/$repo.log" 2>&1 ); then log "$repo ok"
    else
      log "falha $repo — últimas linhas:"; tail -n 25 "/tmp/$repo.log" | sed 's/^/[nimbus]   /'
      # Plano B: o repositório traz o tema já pronto em release/*.tar.xz
      for f in "/tmp/$repo"/release/*.tar.xz; do
        [ -f "$f" ] && tar -xJf "$f" -C /usr/share/themes && log "extraído $(basename "$f")"
      done
    fi
  else log "não baixou $repo"; fi
  rm -rf "/tmp/$repo" "/tmp/$repo.log"
done
log "temas: $(ls /usr/share/themes | tr '\n' ' ')"
GTK_T="WhiteSur-$COR"; ICON_T="WhiteSur-dark"; [ "$COR" = Light ] && ICON_T="WhiteSur"; CURSOR_T="WhiteSur-cursors"
[ -d "/usr/share/themes/$GTK_T" ] || { alt="$(ls /usr/share/themes | grep -m1 -E "^WhiteSur-$COR")"; [ -n "$alt" ] && GTK_T="$alt"; }
XFWM_T="$GTK_T"
[ -d "/usr/share/themes/$XFWM_T/xfwm4" ] || { alt="$(ls -d /usr/share/themes/WhiteSur*$COR*/xfwm4 2>/dev/null | head -1)"; [ -n "$alt" ] && XFWM_T="$(basename "$(dirname "$alt")")"; }
log "tema escolhido: GTK=$GTK_T  janelas=$XFWM_T  ícones=$ICON_T"
[ -d "/usr/share/themes/$GTK_T" ] || { GTK_T="Adwaita-dark"; [ "$COR" = Light ] && GTK_T="Adwaita"; XFWM_T="Default"; }
[ -d "/usr/share/icons/$ICON_T" ] || ICON_T="Adwaita"
[ -d "/usr/share/icons/$CURSOR_T" ] || CURSOR_T="Adwaita"
WALL=/usr/share/backgrounds/nimbus/aurora-escuro.jpg; [ "$COR" = Light ] && WALL=/usr/share/backgrounds/nimbus/aurora-claro.jpg
N=/usr/share/nimbus

# ---------- identidade do sistema ----------
dpkg-divert --local --rename --add /usr/lib/os-release >/dev/null 2>&1 || true
cat > /usr/lib/os-release <<EOF
PRETTY_NAME="Nimbus OS $VERSAO ($CODINOME)"
NAME="Nimbus OS"
VERSION_ID="$VERSAO"
VERSION="$VERSAO ($CODINOME)"
VERSION_CODENAME=trixie
ID=nimbus
ID_LIKE=debian
LOGO=nimbus
HOME_URL="https://www.debian.org/"
EOF
ln -sf ../usr/lib/os-release /etc/os-release
printf 'Nimbus OS %s (%s) \\n \\l\n\n' "$VERSAO" "$CODINOME" > /etc/issue
printf 'Nimbus OS %s\n' "$VERSAO" > /etc/issue.net
mkdir -p /usr/share/icons/hicolor/scalable/apps && cp $N/nimbus-badge.svg /usr/share/icons/hicolor/scalable/apps/nimbus.svg
mkdir -p /etc/default/grub.d
cat > /etc/default/grub.d/nimbus.cfg <<'EOF'
GRUB_DISTRIBUTOR="Nimbus OS"
GRUB_TIMEOUT=2
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
EOF

# Plymouth
if [ -d /usr/share/plymouth/themes/spinner ]; then
  cp $N/plymouth-marca.png /usr/share/plymouth/themes/spinner/watermark.png
  sed -i -e 's/^BackgroundStartColor=.*/BackgroundStartColor=0x0b1440/' \
         -e 's/^BackgroundEndColor=.*/BackgroundEndColor=0x24134f/' \
         -e 's/^WatermarkVerticalAlignment=.*/WatermarkVerticalAlignment=.42/' \
         /usr/share/plymouth/themes/spinner/spinner.plymouth
  plymouth-set-default-theme spinner || true
  update-initramfs -u -k all || true
fi

# Papel de parede padrão do sistema
update-alternatives --install /usr/share/images/desktop-base/desktop-background desktop-background "$WALL" 90 >/dev/null 2>&1 \
  && update-alternatives --set desktop-background "$WALL" >/dev/null 2>&1 || true

# Instalador (Calamares) com a marca Nimbus
for d in /etc/calamares/branding/*/; do
  [ -f "$d/branding.desc" ] || continue
  sed -i -E \
    -e 's/^( *(productName|shortProductName|versionedName|shortVersionedName): ).*/\1"Nimbus OS"/' \
    -e "s/^( *(version|shortVersion): ).*/\1\"$VERSAO\"/" \
    -e 's/^( *bootloaderEntryName: ).*/\1"nimbus"/' "$d/branding.desc"
  for k in productLogo productIcon productWelcome; do
    img="$(sed -n -E "s/^ *$k: *\"?([^\"]+)\"?.*/\1/p" "$d/branding.desc" | head -1)"
    [ -n "$img" ] && [ "${img##*.}" = png ] && cp $N/nimbus-badge.png "$d/$img"
  done
done

# Temas para apps GTK4/GNOME
cat > /usr/share/glib-2.0/schemas/90_nimbus.gschema.override <<EOF
[org.gnome.desktop.interface]
color-scheme='$( [ "$COR" = Dark ] && echo prefer-dark || echo default )'
gtk-theme='$GTK_T'
icon-theme='$ICON_T'
cursor-theme='$CURSOR_T'
font-name='Inter 10'
EOF
glib-compile-schemas /usr/share/glib-2.0/schemas || true

# ---------- app "Sobre o Nimbus" ----------
cat > /usr/local/bin/nimbus-sobre <<'PY'
#!/usr/bin/env python3
import gi, platform, shutil, subprocess
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, Gdk, GdkPixbuf

def ler(p, chave):
    try:
        for l in open(p):
            if l.startswith(chave):
                return l
    except OSError:
        pass
    return ""

def cpu():
    l = ler("/proc/cpuinfo", "model name")
    return l.split(":", 1)[1].strip() if l else platform.machine()

def mem():
    l = ler("/proc/meminfo", "MemTotal")
    return f"{int(l.split()[1]) / 1048576:.1f} GB" if l else "?"

def disco():
    u = shutil.disk_usage("/")
    return f"{u.free / 1e9:.0f} GB livres de {u.total / 1e9:.0f} GB"

def versao():
    l = ler("/etc/os-release", "VERSION=")
    return "Versão " + l.split("=", 1)[1].strip().strip('"') if l else ""

CSS = b".titulo{font-size:28px;font-weight:800}.versao{opacity:.55}.rot{opacity:.55;font-weight:600}"

class Sobre(Gtk.Window):
    def __init__(self):
        super().__init__(title="Sobre o Nimbus")
        self.set_resizable(False); self.set_position(Gtk.WindowPosition.CENTER)
        css = Gtk.CssProvider(); css.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4, margin=30)
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file_at_size("/usr/share/nimbus/nimbus-badge.svg", 120, 120)
            box.pack_start(Gtk.Image.new_from_pixbuf(pb), False, False, 10)
        except Exception:
            pass
        t = Gtk.Label(label="Nimbus OS"); t.get_style_context().add_class("titulo")
        v = Gtk.Label(label=versao()); v.get_style_context().add_class("versao")
        box.pack_start(t, False, False, 0); box.pack_start(v, False, False, 0)
        grid = Gtk.Grid(column_spacing=14, row_spacing=8, margin_top=20, halign=Gtk.Align.CENTER)
        for i, (k, val) in enumerate([("Processador", cpu()), ("Memória", mem()),
                                      ("Disco", disco()), ("Kernel", platform.release())]):
            a = Gtk.Label(label=k, xalign=1); a.get_style_context().add_class("rot")
            b = Gtk.Label(label=val, xalign=0); b.set_line_wrap(True); b.set_max_width_chars(32)
            grid.attach(a, 0, i, 1, 1); grid.attach(b, 1, i, 1, 1)
        box.pack_start(grid, False, False, 0)
        btn = Gtk.Button(label="Abrir Gerenciador de Tarefas…", margin_top=22, halign=Gtk.Align.CENTER)
        btn.connect("clicked", lambda *_: subprocess.Popen(["gnome-system-monitor"]))
        box.pack_start(btn, False, False, 0)
        self.add(box)

w = Sobre(); w.connect("destroy", Gtk.main_quit); w.show_all(); Gtk.main()
PY
chmod +x /usr/local/bin/nimbus-sobre
cat > /usr/share/applications/nimbus-sobre.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Sobre o Nimbus
Comment=Informações deste computador
Exec=nimbus-sobre
Icon=nimbus
Categories=System;
EOF

# ---------- nomes dos apps em português ----------
mkdir -p /usr/local/share/applications
achar() { for f in "$@"; do [ -f "/usr/share/applications/$f" ] && { echo "$f"; return; }; done; }
renomear() {
  local f="$1" nome="$2"; [ -n "$f" ] || return 0
  awk -v n="$nome" '/^\[/{sec=$0} sec=="[Desktop Entry]" && /^Name(\[[^]]*\])?=/{ if(!d){print "Name=" n; d=1}; next } {print}' \
    "/usr/share/applications/$f" > "/usr/local/share/applications/$f"
}
caminho() { [ -f "/usr/local/share/applications/$1" ] && echo "/usr/local/share/applications/$1" || echo "/usr/share/applications/$1"; }
D_ARQ=$(achar thunar.desktop org.xfce.thunar.desktop);                       renomear "$D_ARQ" "Arquivos"
D_TAR=$(achar org.gnome.SystemMonitor.desktop gnome-system-monitor.desktop); renomear "$D_TAR" "Gerenciador de Tarefas"
D_TER=$(achar xfce4-terminal.desktop org.xfce.terminal.desktop);             renomear "$D_TER" "Terminal"
D_EDI=$(achar org.xfce.mousepad.desktop mousepad.desktop);                   renomear "$D_EDI" "Editor de Texto"
D_CAL=$(achar org.gnome.Calculator.desktop gnome-calculator.desktop);        renomear "$D_CAL" "Calculadora"
D_FOT=$(achar org.xfce.ristretto.desktop ristretto.desktop);                 renomear "$D_FOT" "Fotos"
D_AJU=$(achar xfce-settings-manager.desktop org.xfce.settings.manager.desktop); renomear "$D_AJU" "Ajustes do Sistema"
D_VID=$(achar vlc.desktop);                                                  renomear "$D_VID" "Vídeos"
D_INS=$(achar install-debian.desktop calamares.desktop);                     renomear "$D_INS" "Instalar Nimbus OS"

# ---------- pasta modelo de todo usuário novo (/etc/skel) ----------
S=/etc/skel
L="$S/.config/plank/dock1/launchers"; mkdir -p "$L"
ITENS=()
addi() { [ -n "$2" ] || return 0; local a="$2"; [[ "$a" == docklet://* ]] || a="file://$(caminho "$2")"
         printf '[PlankDockItemPreferences]\nLauncher=%s\n' "$a" > "$L/$1.dockitem"; ITENS+=("'$1.dockitem'"); }
addi arquivos "$D_ARQ"; addi chrome "$CHROME_DESKTOP"; addi terminal "$D_TER"; addi editor "$D_EDI"
addi fotos "$D_FOT"; addi calculadora "$D_CAL"; addi tarefas "$D_TAR"; addi ajustes "$D_AJU"; addi lixeira "docklet://trash"
DOCK_ITEMS="[$(IFS=,; echo "${ITENS[*]}")]"

mkdir -p "$S/.local/share/plank/themes/Nimbus"
if [ "$COR" = Dark ]; then F1="44;;44;;52;;175"; F2="30;;30;;36;;175"; OU="255;;255;;255;;38"; IN="255;;255;;255;;16"
else F1="255;;255;;255;;150"; F2="240;;240;;245;;150"; OU="0;;0;;0;;30"; IN="255;;255;;255;;90"; fi
cat > "$S/.local/share/plank/themes/Nimbus/dock.theme" <<EOF
[PlankTheme]
TopRoundness=16
BottomRoundness=16
LineWidth=1
OuterStrokeColor=$OU
FillStartColor=$F1
FillEndColor=$F2
InnerStrokeColor=$IN

[PlankDockTheme]
HorizPadding=7
TopPadding=5
BottomPadding=7
ItemPadding=7
IndicatorSize=3
IconShadowSize=3
UrgentBounceHeight=1.6666666666666667
LaunchBounceHeight=0.625
FadeOpacity=1
ClickTime=300
UrgentBounceTime=600
LaunchBounceTime=600
ActiveTime=300
SlideTime=300
FadeTime=250
HideTime=150
GlowSize=30
GlowTime=10000
GlowPulseTime=2000
UrgentHueShift=150
ItemMoveTime=450
CascadeHide=true
EOF

mkdir -p "$S/.config/rofi"
if [ "$COR" = Dark ]; then RB="#1c1c22e6"; RF="#f2f2f7"; RI="#ffffff14"; RS="#8e8e93"
else RB="#f7f7faeb"; RF="#1c1c1e"; RI="#00000010"; RS="#6e6e73"; fi
cat > "$S/.config/rofi/config.rasi" <<EOF
configuration { modi: "drun,window,run"; show-icons: true; icon-theme: "$ICON_T";
  display-drun: ""; drun-display-format: "{name}"; font: "Inter 13"; kb-cancel: "Escape,Super+space"; }
* { bg: $RB; fg: $RF; inp: $RI; sub: $RS; sel: #0a84ffd9; background-color: transparent; text-color: @fg; }
window { width: 660px; location: center; anchor: center; y-offset: -140px; border-radius: 18px;
  border: 1px; border-color: #ffffff22; background-color: @bg; padding: 10px; }
mainbox  { children: [ inputbar, listview ]; spacing: 8px; }
inputbar { children: [ entry ]; padding: 12px 14px; border-radius: 12px; background-color: @inp; }
entry    { placeholder: "Pesquisa Spotlight"; placeholder-color: @sub; font: "Inter 17"; }
listview { lines: 7; scrollbar: false; fixed-height: false; spacing: 2px; }
element  { padding: 8px 12px; border-radius: 10px; spacing: 12px; }
element selected { background-color: @sel; text-color: #ffffff; }
element-icon { size: 30px; background-color: inherit; }
element-text { vertical-align: 0.5; background-color: inherit; text-color: inherit; }
EOF

if [ "$COR" = Dark ]; then PC="0.10 0.10 0.12 0.62"; DARK=true; else PC="0.97 0.97 0.98 0.70"; DARK=false; fi
set -- $PC
PANEL="$S/.config/xfce4/xfconf/xfce-perchannel-xml"; mkdir -p "$PANEL" /etc/xdg/xfce4/xfconf/xfce-perchannel-xml
cat > "$PANEL/xfce4-panel.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="dark-mode" type="bool" value="$DARK"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=6;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="30"/>
      <property name="icon-size" type="uint" value="16"/>
      <property name="background-style" type="uint" value="1"/>
      <property name="background-rgba" type="array">
        <value type="double" value="$1"/><value type="double" value="$2"/>
        <value type="double" value="$3"/><value type="double" value="$4"/>
      </property>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/><value type="int" value="2"/><value type="int" value="3"/>
        <value type="int" value="4"/><value type="int" value="5"/><value type="int" value="6"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="whiskermenu">
      <property name="button-icon" type="string" value="$N/nimbus-logo.svg"/>
      <property name="show-button-title" type="bool" value="false"/>
      <property name="show-button-icon" type="bool" value="true"/>
      <property name="position-search-alternate" type="bool" value="true"/>
      <property name="menu-width" type="int" value="480"/>
      <property name="menu-height" type="int" value="540"/>
    </property>
    <property name="plugin-2" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-3" type="string" value="systray">
      <property name="square-icons" type="bool" value="true"/>
      <property name="icon-size" type="int" value="16"/>
    </property>
    <property name="plugin-4" type="string" value="pulseaudio"/>
    <property name="plugin-5" type="string" value="clock">
      <property name="mode" type="uint" value="2"/>
      <property name="digital-layout" type="uint" value="3"/>
      <property name="digital-time-format" type="string" value="%a %d %b   %H:%M"/>
      <property name="digital-format" type="string" value="%a %d %b   %H:%M"/>
    </property>
    <property name="plugin-6" type="string" value="actions">
      <property name="appearance" type="uint" value="0"/>
    </property>
  </property>
</channel>
EOF
cp "$PANEL/xfce4-panel.xml" /etc/xdg/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml
mkdir -p "$S/.config/xfce4/panel"
printf 'button-icon=%s/nimbus-logo.svg\nshow-button-title=false\nshow-button-icon=true\nposition-search-alternate=true\nmenu-width=480\nmenu-height=540\n' "$N" \
  > "$S/.config/xfce4/panel/whiskermenu-1.rc"

mkdir -p "$S/.config/autostart"
printf '[Desktop Entry]\nType=Application\nName=Nimbus\nExec=nimbus-aplicar 3\nNoDisplay=true\n' > "$S/.config/autostart/nimbus-primeiro-login.desktop"
printf '[Desktop Entry]\nType=Application\nName=Plank\nExec=plank\nNoDisplay=true\n' > "$S/.config/autostart/plank.desktop"
[ -f /etc/xdg/autostart/light-locker.desktop ] && { cp /etc/xdg/autostart/light-locker.desktop "$S/.config/autostart/"; echo "Hidden=true" >> "$S/.config/autostart/light-locker.desktop"; }

cat > /etc/nimbus/nimbus.conf <<EOF
GTK_T="$GTK_T"
XFWM_T="$XFWM_T"
ICON_T="$ICON_T"
CURSOR_T="$CURSOR_T"
WALL="$WALL"
COR="$COR"
DOCK_ITEMS="$DOCK_ITEMS"
CHROME_DESKTOP="$CHROME_DESKTOP"
D_INS="$D_INS"
EOF

# ---------- aplica o visual dentro da sessão (1º login de cada usuário) ----------
cat > /usr/local/bin/nimbus-aplicar <<'APLICAR'
#!/usr/bin/env bash
. /etc/nimbus/nimbus.conf
sleep "${1:-0}"
x() { xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4" 2>/dev/null || xfconf-query -c "$1" -p "$2" -s "$4" 2>/dev/null; }
x xsettings /Net/ThemeName           string "$GTK_T"
x xsettings /Net/IconThemeName       string "$ICON_T"
x xsettings /Gtk/CursorThemeName     string "$CURSOR_T"
x xsettings /Gtk/CursorThemeSize     int    24
x xsettings /Gtk/FontName            string "Inter 10"
x xsettings /Gtk/MonospaceFontName   string "DejaVu Sans Mono 10"
x xsettings /Xft/Antialias           int    1
x xsettings /Xft/HintStyle           string "hintslight"
x xsettings /Xft/RGBA                string "rgb"
x xsettings /Gtk/DecorationLayout    string "close,minimize,maximize:"
x xfwm4 /general/theme               string "$XFWM_T"
x xfwm4 /general/button_layout       string "CHM|"
x xfwm4 /general/title_alignment     string "center"
x xfwm4 /general/title_font          string "Inter Semi-Bold 10"
x xfwm4 /general/use_compositing     bool   true
x xfwm4 /general/show_dock_shadow    bool   false
x xfwm4 /general/placement_ratio     int    100
x xfwm4 /general/placement_mode      string "center"
x xfce4-desktop /desktop-icons/style int 0
for m in $(xrandr --listmonitors 2>/dev/null | awk 'NR>1{print $NF}') $(xfconf-query -c xfce4-desktop -l 2>/dev/null | sed -n 's#^/backdrop/screen0/monitor\([^/]*\)/.*#\1#p' | sort -u); do
  for w in 0 1 2 3; do
    x xfce4-desktop "/backdrop/screen0/monitor$m/workspace$w/last-image" string "$WALL"
    x xfce4-desktop "/backdrop/screen0/monitor$m/workspace$w/image-style" int 5
  done
done
k() { x xfce4-keyboard-shortcuts "/commands/custom/$1" string "$2"; }
k "<Super>space"           "rofi -show drun"
k "<Alt>space"             "rofi -show drun"
k "<Primary><Shift>Escape" "gnome-system-monitor"
k "<Primary><Alt>Delete"   "gnome-system-monitor"
k "<Super>e"               "thunar"
k "<Primary><Alt>t"        "xfce4-terminal"
k "<Super>t"               "xfce4-terminal"
k "<Super>b"               "google-chrome"
k "Print"                  "xfce4-screenshooter"
k "<Shift><Super>s"        "xfce4-screenshooter -r"
ITENS="$DOCK_ITEMS"
# No modo Live, põe "Instalar Nimbus OS" como primeiro ícone do dock
if [ -d /run/live/medium ] && [ -n "$D_INS" ]; then
  f=/usr/local/share/applications/$D_INS; [ -f "$f" ] || f=/usr/share/applications/$D_INS
  mkdir -p ~/.config/plank/dock1/launchers
  printf '[PlankDockItemPreferences]\nLauncher=file://%s\n' "$f" > ~/.config/plank/dock1/launchers/instalar.dockitem
  ITENS="['instalar.dockitem',${DOCK_ITEMS#[}"
fi
P=net.launchpad.plank.dock.settings:/net/launchpad/plank/docks/dock1/
gsettings set $P dock-items     "$ITENS"       2>/dev/null
gsettings set $P theme          'Nimbus'       2>/dev/null
gsettings set $P icon-size      48             2>/dev/null
gsettings set $P zoom-enabled   true           2>/dev/null
gsettings set $P zoom-percent   160            2>/dev/null
gsettings set $P hide-mode      'window-dodge' 2>/dev/null
gsettings set $P position       'bottom'       2>/dev/null
gsettings set $P alignment      'center'       2>/dev/null
gsettings set $P show-dock-item false          2>/dev/null
[ -n "$CHROME_DESKTOP" ] && xdg-settings set default-web-browser "$CHROME_DESKTOP" 2>/dev/null
pkill -x plank 2>/dev/null; sleep 0.5; (setsid plank >/dev/null 2>&1 &)
xfce4-panel -r 2>/dev/null &
rm -f ~/.config/autostart/nimbus-primeiro-login.desktop
notify-send -i nimbus "Bem-vindo ao Nimbus OS" "Super+Espaço: Spotlight · Ctrl+Shift+Esc: Gerenciador de Tarefas" 2>/dev/null
exit 0
APLICAR
chmod +x /usr/local/bin/nimbus-aplicar

# ---------- tela de login ----------
mkdir -p /etc/lightdm/lightdm.conf.d
printf '[Seat:*]\ngreeter-session=lightdm-gtk-greeter\nuser-session=xfce\n' > /etc/lightdm/lightdm.conf.d/50-nimbus.conf
cat > /etc/lightdm/lightdm-gtk-greeter.conf <<EOF
[greeter]
background=$WALL
user-background=false
theme-name=$GTK_T
icon-theme-name=$ICON_T
cursor-theme-name=$CURSOR_T
cursor-theme-size=24
font-name=Inter 11
xft-antialias=true
xft-hintstyle=hintslight
xft-rgba=rgb
default-user-image=$N/nimbus-badge.png
indicators=~host;~spacer;~clock;~spacer;~session;~a11y;~power
clock-format=%a %d %b   %H:%M
position=50%,center 50%,center
EOF

# ---------- limpeza ----------
apt-get purge -y sassc libglib2.0-dev-bin >/dev/null 2>&1 || true
apt-get autoremove -y || true
apt-get clean
log "Nimbus OS montado."
HOOK
chmod +x config/hooks/normal/9000-nimbus.hook.chroot

# ---------------------------------------------------------------------
msg "Construindo a ISO (demora de 20 a 60 minutos)…"
lb build 2>&1 | tee "$B/build.log"
ISO="$(ls "$B"/*.iso 2>/dev/null | head -1 || true)"
[ -n "$ISO" ] || erro "A ISO não foi gerada. Veja o final de $B/build.log"

mkdir -p "$AQUI/saida"
FINAL="$AQUI/saida/nimbus-os-$VERSAO-amd64.iso"
mv "$ISO" "$FINAL"
( cd "$AQUI/saida" && sha256sum "$(basename "$FINAL")" > "$(basename "$FINAL").sha256" )
cp "$B/build.log" "$AQUI/saida/build.log"
msg "Pronto!  $(du -h "$FINAL" | cut -f1)  →  saida/$(basename "$FINAL")"
