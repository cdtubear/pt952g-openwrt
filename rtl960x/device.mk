define Device/yhtc_pt952g
  SOC := rtl9603
  DEVICE_VENDOR := YHTC
  DEVICE_MODEL := PT952G
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_SIZE := 8m
  DEVICE_PACKAGES := kmod-usb-net kmod-usb-net-rndis kmod-usb-net-cdc-ncm \
                     kmod-usb-net-cdc-ether kmod-usb-serial kmod-usb-serial-option \
                     kmod-usb-storage usb-modeswitch \
                     kmod-ledtrig-netdev kmod-ledtrig-usbdev kmod-ledtrig-timer \
                     uboot-envtools
  IMAGE_SIZE := 24m
  $(Device/kernel-lzma)
  KERNEL := $$(KERNEL) | check-size $$(KERNEL_SIZE)
  IMAGE/sysupgrade.bin := append-rootfs | pad-rootfs | sysupgrade-tar rootfs=$$$$@ | append-metadata
endef
TARGET_DEVICES += yhtc_pt952g
