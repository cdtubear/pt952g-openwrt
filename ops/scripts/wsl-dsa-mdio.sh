#!/bin/sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
echo "=== dsa dir ==="
ls -la $K/drivers/net/dsa/rtl960x/ 2>/dev/null
echo "=== mdio/mii related in dsa.c ==="
grep -n 'mdiobus\|mdio\|mii_bus\|user_mii\|read(' $K/drivers/net/dsa/rtl960x/rtl960x_dsa.c | head -50
echo "=== probe function ==="
grep -n -A80 'static int rtl960x_dsa_probe' $K/drivers/net/dsa/rtl960x/rtl960x_dsa.c | head -120
