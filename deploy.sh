#!/data/data/com.termux/files/usr/bin/bash

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${YELLOW}=== GTA V Termux Deployer (v3) ===${NC}"

OBB_DIR="/sdcard/Android/obb/com.algoartist.gta5native.dev"
DOWNLOAD_DIR="/sdcard/Download"
GAME_ZIP="$DOWNLOAD_DIR/GTA5Webport.zip"
APK_FILE="$DOWNLOAD_DIR/GTA-V.apk"
PATCH_ZIP="$DOWNLOAD_DIR/GTA-V-native-patches.zip"
TEMP_EXTRACT="$DOWNLOAD_DIR/gta5_extracted"

# 1. Extract (Skip if already done to save time)
if [ ! -d "$TEMP_EXTRACT/playgta5-offline" ]; then
    echo -e "\n${YELLOW}[1/4] Extracting 21GB ZIP (This takes a while)...${NC}"
    mkdir -p "$TEMP_EXTRACT"
    7z x "$GAME_ZIP" -o"$TEMP_EXTRACT" -y
else
    echo -e "\n${GREEN}✓ Extraction already complete. Skipping to move...${NC}"
fi

# 2. Find and Move
echo -e "\n${YELLOW}[2/4] Locating data/shaders and moving to OBB...${NC}"
DATA_DIR=$(find "$TEMP_EXTRACT" -type d -name "data" | head -n 1)
SHADERS_DIR=$(find "$TEMP_EXTRACT" -type d -name "shaders" | head -n 1)

if [ -z "$DATA_DIR" ] || [ -z "$SHADERS_DIR" ]; then
    echo -e "${RED}Error: Could not locate data or shaders folders.${NC}"
    exit 1
fi

rish -c "mkdir -p $OBB_DIR"
rish -c "mv $DATA_DIR $OBB_DIR/"
rish -c "mv $SHADERS_DIR $OBB_DIR/"

# Clean up temp folder
rish -c "rm -rf $TEMP_EXTRACT"

# Verify
FILE_COUNT=$(rish -c "find $OBB_DIR -type f | wc -l" | tr -d ' ')
echo -e "${GREEN}✓ Found $FILE_COUNT files in OBB.${NC}"

# 3. Install APK (Using /data/local/tmp to bypass Android 16 restriction)
echo -e "\n${YELLOW}[3/4] Installing APK via /data/local/tmp...${NC}"
rish -c "cp $APK_FILE /data/local/tmp/GTA-V.apk"
rish -c "pm install -r /data/local/tmp/GTA-V.apk"

# 4. Apply Patches
echo -e "\n${YELLOW}[4/4] Applying Native Patches...${NC}"
rish -c "cp $PATCH_ZIP /data/local/tmp/patches.zip"
rish -c "cd $OBB_DIR && unzip -o /data/local/tmp/patches.zip"

echo -e "\n${GREEN}=== ALL DONE! ===${NC}"
echo -e "Try launching the game now!"
