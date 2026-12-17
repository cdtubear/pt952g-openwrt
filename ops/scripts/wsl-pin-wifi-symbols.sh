#!/bin/sh
# Pin all CFG80211/MAC80211 optional Kconfig symbols explicitly so OpenWrt's
# non-interactive syncconfig never hits an un-answered "(NEW)" prompt.
TC=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
tr -d '\r' < "$TC" > "${TC}.lf" && mv "${TC}.lf" "$TC"

# symbols to leave OFF (optional features we don't need)
for s in NL80211_TESTMODE CFG80211_DEVELOPER_WARNINGS CFG80211_CERTIFICATION_ONUS \
         CFG80211_DEBUGFS CFG80211_WEXT CFG80211_KUNIT_TEST \
         MAC80211_KUNIT_TEST MAC80211_MESH MAC80211_LEDS MAC80211_DEBUGFS \
         MAC80211_MESSAGE_TRACING MAC80211_NOINLINE MAC80211_VERBOSE_DEBUG \
         MAC80211_MLME_DEBUG MAC80211_STA_DEBUG MAC80211_HT_DEBUG \
         MAC80211_OCB_DEBUG MAC80211_IBSS_DEBUG MAC80211_PS_DEBUG \
         MAC80211_MPL_DEBUG MAC80211_MPATH_DEBUG MAC80211_MHWMP_DEBUG \
         MAC80211_MESH_SYNC_DEBUG MAC80211_MESH_CSA_DEBUG MAC80211_MESH_PS_DEBUG \
         MAC80211_TDLS_DEBUG MAC80211_DEBUG_COUNTERS; do
  sed -i -E "s/^CONFIG_${s}=.*$/# CONFIG_${s} is not set/" "$TC"
  grep -q "^# CONFIG_${s} is not set$" "$TC" || echo "# CONFIG_${s} is not set" >> "$TC"
done
# symbols we want ON
for s in WIRELESS_EXT WEXT_CORE CFG80211_REQUIRE_SIGNED_REGDB CFG80211_USE_KERNEL_REGDB_KEYS CFG80211_DEFAULT_PS CFG80211_CRDA_SUPPORT MAC80211_HAS_RC MAC80211_RC_MINSTREL; do
  sed -i -E "s/^# CONFIG_${s} is not set$/CONFIG_${s}=y/; s/^CONFIG_${s}=.*$/CONFIG_${s}=y/" "$TC"
  grep -q "^CONFIG_${s}=y$" "$TC" || echo "CONFIG_${s}=y" >> "$TC"
done
echo "=== pinned target config ==="
grep -cE 'CFG80211|MAC80211|NL80211' "$TC"

# regenerate kernel .config from target config via OpenWrt prepare
cd /srv/openwrt
rm -f "$K/.configured"
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi4.log 2>&1
echo BUILD_EXIT=$?
tail -4 /srv/full-build-wifi4.log
