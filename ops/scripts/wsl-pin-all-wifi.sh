#!/bin/sh
# Pin EVERY config symbol introduced by cfg80211/mac80211 into the target
# config, so non-interactive syncconfig never hits "(NEW)" prompts.
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
TC=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
tr -d '\r' < "$TC" > "${TC}.lf" && mv "${TC}.lf" "$TC"

# collect all symbols from wireless Kconfigs
SYMS=$(cat "$K/net/wireless/Kconfig" "$K/net/mac80211/Kconfig" $(find "$K/drivers/net/wireless" -name Kconfig) 2>/dev/null | \
      grep -E '^(menu)?config ' | awk '{print $2}' | sort -u)

# symbols explicitly wanted ON
ON='WIRELESS_EXT WEXT_CORE CFG80211 CFG80211_HEADERS CFG80211_REQUIRE_SIGNED_REGDB CFG80211_USE_KERNEL_REGDB_KEYS CFG80211_DEFAULT_PS CFG80211_CRDA_SUPPORT MAC80211 MAC80211_HAS_RC MAC80211_RC_MINSTREL MAC80211_RC_DEFAULT_MINSTREL'
# everything else OFF (safe defaults for our AP-only use)
for s in $SYMS; do
  want_off=1
  for o in $ON; do [ "$s" = "$o" ] && want_off=0 && break; done
  # remove any existing line for this symbol
  sed -i -E "/^#? *CONFIG_${s}(=|$)/d" "$TC"
  if [ $want_off -eq 1 ]; then
    echo "# CONFIG_${s} is not set" >> "$TC"
  else
    echo "CONFIG_${s}=y" >> "$TC"
  fi
done
echo "pinned $(echo $SYMS | wc -w) wifi symbols"

cd /srv/openwrt
rm -f "$K/.configured"
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi5.log 2>&1
echo BUILD_EXIT=$?
tail -4 /srv/full-build-wifi5.log
