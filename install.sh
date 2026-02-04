#!/data/data/com.termux/files/usr/bin/bash

# ==============================================================================
# MOLTBOT / CLAWDBOT MASTER INSTALLER v61.1 - FIX CONFLICTO NDK
# - Mantiene 100% la lógica de la v61.0.
# - FIX CRÍTICO: El lanzador ahora "desactiva" la variable NDK antes de iniciar.
# - FIX NPM: Agrega la variable al .bashrc para que puedas instalar Gemini después.
# ==============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'
PREFIX='/data/data/com.termux/files/usr'
BASHRC="$HOME/.bashrc"

clear
echo -e "${CYAN}====================================================${NC}"
echo -e "${CYAN}      MOLTBOT / CLAWDBOT - MASTER v61.1             ${NC}"
echo -e "${CYAN}====================================================${NC}"

# --- 1. BOOTSTRAP DE HERRAMIENTAS ---
echo -e "${YELLOW}[1/8] Preparando entorno base y compiladores...${NC}"
pkg update -y && pkg upgrade -y
PKGS="nodejs-lts git jq debianutils proot python make clang binutils pkg-config libvips libvips-static libarchive xorgproto libandroid-wordexp-static fftw chromium cmake ninja glib"
for pkg in $PKGS; do 
    if ! pkg list-installed "$pkg" 2>/dev/null | grep -q "$pkg"; then 
        pkg install -y "$pkg" >/dev/null 2>&1
    fi
done

# --- 2. CONFIGURACIÓN DE CONSTRUCCIÓN ---
export SHARP_FORCE_GLOBAL_LIBVIPS=1
export npm_config_build_from_source=true
export npm_config_nodedir="$PREFIX"
export npm_config_android_ndk_path="$PREFIX" 

echo -e "${YELLOW}[2/8] Instalando PM2 y herramientas globales...${NC}"
npm install -g node-gyp pm2 node-addon-api --no-audit >/dev/null 2>&1
npm config set node_gyp "$(which node-gyp)"

cat <<EOF > "$PREFIX/bin/run-linux"
#!/data/data/com.termux/files/usr/bin/bash
exec termux-chroot "\$@"
EOF
chmod +x "$PREFIX/bin/run-linux"

# --- 3. INSTALACIÓN CON AUDITORÍA RECURSIVA ---
echo -e "${YELLOW}[3/8] Instalando motor con auditoría de Placeholder...${NC}"
npm uninstall -g openclaw clawdbot >/dev/null 2>&1
npm install -g openclaw --no-audit --loglevel=error

NPM_ROOT=$(npm config get prefix)
MOLT_DIR="$NPM_ROOT/lib/node_modules/moltbot"

if grep -r "hello, openclaw" "$MOLT_DIR" >/dev/null 2>&1; then
    echo -e "${RED}  [!] Placeholder detectado. Migrando a ClawdBot...${NC}"
    npm uninstall -g  >/dev/null 2>&1
    npm install -g openclaw --no-audit --loglevel=error --build-from-source
    CORE_PKG="openclaw"
else
    echo -e "${GREEN}  [OK] Motor real detectado.${NC}"
    CORE_PKG="openclaw"
fi

INSTALL_DIR="$NPM_ROOT/lib/node_modules/$CORE_PKG"
if [ ! -d "$INSTALL_DIR" ]; then echo -e "${RED}ERROR: Falló la instalación.${NC}"; exit 1; fi

# --- 4. REPARACIÓN DE SMITHY & ESM ---
echo -e "${YELLOW}[4/8] Aplicando parches ESM y Smithy...${NC}"
find "$INSTALL_DIR/node_modules/@smithy" -type f \( -name "*.mjs" -o -name "*.js" \) -exec sed -i 's|from "./config"|from "./config.js"|g' {} + 2>/dev/null
find "$INSTALL_DIR/node_modules/@smithy" -type f \( -name "*.mjs" -o -name "*.js" \) -exec sed -i -E "s/from '(\.[^']*)'/from '\1.js'/g" {} + 2>/dev/null

# --- 5. PARCHE CLIPBOARD ---
echo -e "${YELLOW}[5/8] Parcheando Clipboard...${NC}"
MISSING_MOD="$INSTALL_DIR/node_modules/@mariozechner/clipboard-android-arm64"
mkdir -p "$MISSING_MOD"
echo 'module.exports={read:()=>Promise.resolve(""),write:()=>Promise.resolve(),readSync:()=>"",writeSync:()=>{}};' > "$MISSING_MOD/index.js"
echo '{"name":"@mariozechner/clipboard-android-arm64","version":"1.0.0","main":"index.js"}' > "$MISSING_MOD/package.json"

# --- 6. LOCALIZACIÓN ENTRY POINT ---
echo -e "${YELLOW}[6/8] Localizando punto de entrada...${NC}"
cd "$INSTALL_DIR"
MAIN_FILE=$(jq -r '.main // "index.js"' package.json 2>/dev/null || echo "index.js")
BIN_FILE=$(jq -r '.bin.moltbot // .bin.clawdbot // .bin // empty' package.json 2>/dev/null)

if [ ! -z "$BIN_FILE" ] && [ "$BIN_FILE" != "null" ]; then 
    ENTRY_POINT="$INSTALL_DIR/$BIN_FILE"
else 
    ENTRY_POINT="$INSTALL_DIR/$MAIN_FILE"
fi

FINAL_JS=$(realpath "$ENTRY_POINT" 2>/dev/null)
if [ ! -f "$FINAL_JS" ]; then
    FINAL_JS=$(find "$INSTALL_DIR" -type f -name "index.js" | grep "dist" | head -n 1)
fi

# --- 7. LANZADOR v61.1 (FIX: UNSET NDK PATH) ---
echo -e "${YELLOW}[7/8] Generando lanzador definitivo (Blindado)...${NC}"
LAUNCHER="$PREFIX/bin/openclaw"
rm -f "$LAUNCHER"

# AQUÍ ESTÁ EL CAMBIO CLAVE: unset npm_config_android_ndk_path
cat <<EOF > "$LAUNCHER"
#!/data/data/com.termux/files/usr/bin/bash
# Limpiamos la variable que rompe openclaw pero es necesaria para Gemini
unset npm_config_android_ndk_path

export NODE_PATH="$INSTALL_DIR/node_modules:$NPM_ROOT/lib/node_modules"
export TMPDIR="$PREFIX/tmp"
export PM2_HOME="\$HOME/.pm2"
export PUPPETEER_SKIP_CHROMIUM_DOWNLOAD=true
export SHARP_FORCE_GLOBAL_LIBVIPS=1
export XDG_CONFIG_HOME="\$HOME/.config"

NODE_BIN="$PREFIX/bin/node"
JS_FILE="$FINAL_JS"

if [ ! -f "\$JS_FILE" ]; then
    echo "Error Fatal: El archivo del bot no existe en \$JS_FILE"
    exit 1
fi

case "\$1" in
    onboard) run-linux "\$NODE_BIN" "\$JS_FILE" onboard ;;
    start)   run-linux "\$NODE_BIN" "\$JS_FILE" gateway ;;
    up)
        mkdir -p "\$PM2_HOME/logs"
        run-linux pm2 kill >/dev/null 2>&1
        run-linux pm2 start "\$NODE_BIN" --name "openclaw" -- "\$JS_FILE" gateway
        run-linux pm2 save >/dev/null 2>&1
        echo "Bot iniciado correctamente." ;;
    status|list) run-linux pm2 list ;;
    logs)    run-linux pm2 logs openclaw --lines 50 ;;
    stop)    run-linux pm2 stop openclaw ;;
    *)       run-linux "\$NODE_BIN" "\$JS_FILE" "\$@" ;;
esac
EOF
chmod +x "$LAUNCHER"
ln -sf "$LAUNCHER" "$PREFIX/bin/openclaw"

# --- 8. FIX GLOBAL Y LIMPIEZA (Para Gemini CLI y usuario) ---
echo -e "${YELLOW}[8/8] Configurando entorno de usuario...${NC}"

# Limpiamos variables de sesión actuales
unset npm_config_build_from_source
unset SHARP_FORCE_GLOBAL_LIBVIPS

# En lugar de configurar npm global (que es peligroso), lo agregamos al bashrc
# Esto permite instalar Gemini luego, pero como el lanzador de arriba hace 'unset',
# MoltBot funcionará bien.
if ! grep -q "npm_config_android_ndk_path" "$BASHRC"; then
    echo -e "\n# Fix para compilar modulos nativos (Gemini CLI, etc)" >> "$BASHRC"
    echo "export npm_config_android_ndk_path=\"$PREFIX\"" >> "$BASHRC"
    echo -e "${GREEN}Variable agregada a .bashrc para futuras instalaciones.${NC}"
fi

# Aplicamos la variable en la sesión actual por si el usuario quiere instalar algo ya
export npm_config_android_ndk_path="$PREFIX"

echo -e ""
echo -e "${GREEN}====================================================${NC}"
echo -e "${GREEN}      ¡INSTALACIÓN COMPLETADA v61.1!                ${NC}"
echo -e "===================================================="
echo -e "Motor: $CORE_PKG"
echo -e "OpenClaw Fix: 'unset' aplicado en el lanzador (no fallará)."
echo -e "Gemini Fix: Variable exportada en .bashrc (funcionará)."
echo -e "===================================================="
echo -e "${CYAN}NOTA: Si vas a usar Gemini CLI ahora mismo, ejecuta:${NC}"
echo -e "source ~/.bashrc"