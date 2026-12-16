#!/bin/sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
F=$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c
echo "=== user_mii / mdiobus register ==="
grep -n 'user_mii\|mdiobus_register\|mii_bus\|of_mdiobus\|dsa_switch_ops\|\.setup' $F | head -30
echo "=== setup function ==="
grep -n -A70 'static int rtl960x_dsa_setup' $F | head -90
echo "=== phy_ocp_read ==="
sed -n '285,360p' $F
