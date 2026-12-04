#
# SPDX-FileCopyrightText: 2025 The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

COMMON_PATH := device/samsung/exynos7885-common

BOARD_VENDOR := samsung

# SLSI Linaro
include hardware/samsung_slsi-linaro/config/BoardConfig7885.mk

BOARD_HWJPEG_ANDROID_VERSION := 11

# BOARD_HWJPEG_ANDROID_VERSION is a legacy Android.mk variable and nothing in
# the Soong build reads it: after libhwjpeg was converted to Android.bp the
# version reaches the module only through the soong config variable, so on this
# device the select() fell through to the module default (13). That changes
# exif_attribute_t (model[32] -> model[64], plus offset_time[7] from 11), so our
# libhwjpeg read the vendor camera blob's exif picture size from the wrong
# offset: the HAL log showed "Inconsistant image dimension: Exif 0x0, Thumb
# 2880x2156" and hardware JPEG encode aborted. Wire the board value through the
# mechanism hardware/samsung_slsi-linaro/config/BoardConfig9610.mk uses.
$(call soong_config_set,libhwjpeg,HWJPEG_ANDROID_VERSION,$(BOARD_HWJPEG_ANDROID_VERSION))

# Architecture
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := cortex-a53

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv8-a
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := cortex-a53

# Build system
BUILD_BROKEN_DUP_RULES := true
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true

# Camera
ifneq ($(TARGET_DEVICE),a10)
$(call soong_config_set,exynos7885CameraVars,extra_ids,50)
endif

# Display
BOARD_MINIMUM_DISPLAY_BRIGHTNESS := 1

# DTBO
BOARD_KERNEL_SEPARATED_DTBO := true
BOARD_DTBO_CFG := $(COMMON_PATH)/configs/kernel/$(TARGET_DEVICE).cfg

# Init
$(call soong_config_set,libinit,vendor_init_lib,//$(COMMON_PATH):libinit_exynos7885)

# Kernel
BOARD_KERNEL_IMAGE_NAME := Image
BOARD_KERNEL_BASE := 0x10000000
BOARD_KERNEL_OFFSET := 0x00008000
BOARD_KERNEL_PAGESIZE := 2048
BOARD_RAMDISK_OFFSET := 0x01000000
BOARD_TAGS_OFFSET := 0x00000100
BOARD_BOOTIMG_HEADER_VERSION := 1

BOARD_MKBOOTIMG_ARGS := --base $(BOARD_KERNEL_BASE)
BOARD_MKBOOTIMG_ARGS += --pagesize $(BOARD_KERNEL_PAGESIZE)
BOARD_MKBOOTIMG_ARGS += --kernel_offset $(BOARD_KERNEL_OFFSET)
BOARD_MKBOOTIMG_ARGS += --ramdisk_offset $(BOARD_RAMDISK_OFFSET)
BOARD_MKBOOTIMG_ARGS += --tags_offset $(BOARD_TAGS_OFFSET)
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOTIMG_HEADER_VERSION)

TARGET_KERNEL_SOURCE := kernel/samsung/exynos7885
TARGET_KERNEL_NO_GCC := true

# Tool pinning for the kernel make invocation.
#
# TARGET_KERNEL_NO_GCC=true makes vendor/lineage/build/tasks/kernel.mk skip its
# LLVM branch, so kernel/Makefile resolves
#     OBJCOPY ?= $(CROSS_COMPILE)objcopy
# and CROSS_COMPILE is not passed on the a30s (the CLANG_TRIPLE a few lines up
# below is what selects clang). That leaves OBJCOPY naming a binary that is not
# on PATH, and because arch/arm64/boot/Makefile now genuinely RUNS its objcopy
# (it used to be skipped by if_changed), the build died with:
#     OBJCOPY arch/arm64/boot/Image
#     make[2]: OBJCOPY: No such file or directory        (Error 127)
#
# Pass the llvm binutils explicitly, next to CLANG_TRIPLE, so the objcopy is
# found. Portable: an exported TARGET_KERNEL_CLANG_PATH (derp_env.sh on the
# native Arch host) wins; otherwise fall back to $(HOME)/toolchains, which is
# /root/toolchains on WSL. The old `:= /root/toolchains` ignored the env.
TARGET_KERNEL_CLANG_PATH ?= $(HOME)/toolchains
TARGET_KERNEL_ADDITIONAL_FLAGS := CLANG_TRIPLE=aarch64-linux-gnu-
TARGET_KERNEL_ADDITIONAL_FLAGS += CROSS_COMPILE=aarch64-linux-gnu-
TARGET_KERNEL_ADDITIONAL_FLAGS += OBJCOPY=$(TARGET_KERNEL_CLANG_PATH)/bin/llvm-objcopy
TARGET_KERNEL_ADDITIONAL_FLAGS += OBJDUMP=$(TARGET_KERNEL_CLANG_PATH)/bin/llvm-objdump
TARGET_KERNEL_ADDITIONAL_FLAGS += NM=$(TARGET_KERNEL_CLANG_PATH)/bin/llvm-nm
TARGET_KERNEL_ADDITIONAL_FLAGS += AR=$(TARGET_KERNEL_CLANG_PATH)/bin/llvm-ar
TARGET_KERNEL_ADDITIONAL_FLAGS += STRIP=$(TARGET_KERNEL_CLANG_PATH)/bin/llvm-strip

# Keymaster
$(call soong_config_set,samsungVars,target_keymaster4_library,//vendor/samsung/exynos7885-common:libskeymaster4device)

# Manifest
DEVICE_MANIFEST_FILE := $(COMMON_PATH)/manifest.xml
DEVICE_MATRIX_FILE := $(COMMON_PATH)/compatibility_matrix.xml
DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE := \
    hardware/samsung/vintf/samsung_framework_compatibility_matrix.xml

ifneq ($(filter a30,$(TARGET_DEVICE)),)
DEVICE_MANIFEST_FILE += $(COMMON_PATH)/manifest_touch_tsgesture.xml
else
DEVICE_MANIFEST_FILE += $(COMMON_PATH)/manifest_touch.xml
endif

# NFC
ODM_MANIFEST_SKUS += NFC
ODM_MANIFEST_NFC_FILES := $(COMMON_PATH)/manifest_nfc.xml

# Partitions
BOARD_BOOTIMAGE_PARTITION_SIZE := 37748736
BOARD_DTBIMG_PARTITION_SIZE := 8388608
BOARD_DTBOIMG_PARTITION_SIZE := 8388608
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_CACHEIMAGE_FILE_SYSTEM_TYPE := ext4
BOARD_FLASH_BLOCK_SIZE := 131072
TARGET_COPY_OUT_VENDOR := vendor

BOARD_USES_METADATA_PARTITION := true

# Platform
TARGET_BOARD_PLATFORM := exynos7885
TARGET_BOOTLOADER_BOARD_NAME := $(TARGET_SOC)

# Properties
TARGET_VENDOR_PROP += $(COMMON_PATH)/vendor.prop

# Recovery
TARGET_RECOVERY_FSTAB := $(COMMON_PATH)/rootdir/etc/fstab.exynos7885
TARGET_RECOVERY_PIXEL_FORMAT := ABGR_8888
BOARD_INCLUDE_RECOVERY_DTBO := true

# Releasetools
TARGET_RELEASETOOLS_EXTENSIONS := $(COMMON_PATH)/releasetools

# Rootdir
BOARD_ROOT_EXTRA_FOLDERS := factory
BOARD_ROOT_EXTRA_SYMLINKS := /factory:/efs

# RIL
ENABLE_VENDOR_RIL_SERVICE := true

# Sepolicy
BOARD_SEPOLICY_TEE_FLAVOR := teegris
include device/lineage/sepolicy/exynos/sepolicy.mk
include device/samsung_slsi/sepolicy/sepolicy.mk
include hardware/samsung-ext/interfaces/sepolicy/SEPolicy.mk
BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor
SYSTEM_EXT_PUBLIC_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/public
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/private

# UFFD GC
OVERRIDE_ENABLE_UFFD_GC := false

# Vibrator
$(call soong_config_set_bool,samsungVibratorVars,duration_amplitude,true)

# Wifi
BOARD_WLAN_DEVICE                := slsi
WPA_SUPPLICANT_VERSION           := VER_0_8_X
BOARD_WPA_SUPPLICANT_DRIVER      := NL80211
BOARD_WPA_SUPPLICANT_PRIVATE_LIB := lib_driver_cmd_$(BOARD_WLAN_DEVICE)
BOARD_HOSTAPD_DRIVER             := NL80211
BOARD_HOSTAPD_PRIVATE_LIB        := lib_driver_cmd_$(BOARD_WLAN_DEVICE)
WIFI_HIDL_FEATURE_DUAL_INTERFACE := true
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true

# zram backing_dev: init must open the swap partition O_RDWR. See
# sepolicy/vendor/init_swap_block_device.te for the measurement.
BOARD_SEPOLICY_M4DEFS += init_swap_block_device.te
BOARD_SEPOLICY_M4DEFS_FILE(init_swap_block_device.te) := \
    device/samsung/exynos7885-common/sepolicy/vendor/init_swap_block_device.te

# HWC soong config
#
# The SLSI Linaro config include near the top of this file pulls in
# hardware/samsung_slsi-linaro/config/hwc.mk, which translates the legacy
# BOARD_* flags into the exynos_hwc soong config that the converted
# libhwc2.1/hwc3 Android.bp files read. That include runs before TARGET_ARCH
# and BOARD_MINIMUM_DISPLAY_BRIGHTNESS are set below, so hwc.mk's conditions
# for USES_ARCH_ARM64 and MINIMUM_DISPLAY_BRIGHTNESS would evaluate empty.
# Re-include it here, once every board variable is defined; soong_config_set
# is an idempotent assignment, so the earlier include is simply overwritten
# with the same values plus the ones that were still unset at that point.
include hardware/samsung_slsi-linaro/config/hwc.mk

#
# Recovery hands out a root shell by design
#
# AOSP builds the recovery ramdisk by rsync-ing the BOOT ramdisk root and then
# regenerating prop.default from the product's build props, default.prop being a
# symlink to it. On a `user` product that leaf then reads ro.secure=1 and
# ro.adb.secure=1, which has two different consequences in recovery:
#   * ro.secure=1 -> adbd's should_drop_privileges() (packages/modules/adb/daemon/
#     main.cpp) returns true and adbd re-executes as uid 2000, i.e. "shell" even
#     though init.rc starts it `user root --root_seclabel=u:r:su:s0`.
#       ro.secure=0 -> adbd stays root. THIS IS THE ROOT SHELL.
#   * ro.adb.secure=1 -> adbd demands a host key. Against this tree's intentionally
#     empty /product/etc/security/adb_keys (issue #8 bug 7) `adb shell` answers
#     "unauthorized" / "error: closed", so the one environment where a user must be
#     able to repair the device is the one that refuses them.
#
# MEASURED CORRECTION (2026-11-26, this device): ro.adb.secure=0 does NOT give
# "authentication not required" here, and shipping it alone left the recovery
# adb unusable. adbd only ever *relaxes* auth inside
#     if (device_unlocked || ANDROID_DEBUGGABLE || __android_log_is_debuggable())
# (packages/modules/adb/daemon/main.cpp:219-230), where device_unlocked means
# ro.boot.verifiedbootstate == "orange". This phone boots green
# (ro.boot.verifiedbootstate=green, measured in /cache/recovery/last_log) and a
# `user` product leaves ro.debuggable=0, so that branch is never entered and
# auth_required keeps its static default of true (daemon/auth.cpp:82) no matter what
# ro.adb.secure says. The menu's `setprop ro.adb.secure.recovery 0` is ANDed inside
# the same closed branch and is equally inert.
#
# So the key is shipped instead of auth being dropped: adbd reads /adb_keys
# (frameworks/native/libs/adbd_auth/adbd_auth.cpp:367) and authorizes a matching
# signature without any prompt. /adb_keys in the recovery root is a symlink to
# /product/etc/security/adb_keys, which is that same deliberately empty file, so it
# is replaced here by copy -- recovery only, Android's keystore stays empty.
# ro.adb.secure=0 is still written: it is inert today and becomes the real switch
# the moment the boot is orange or ro.debuggable is 1.
# ro.debuggable is deliberately NOT set: recovery's init.rc carries
# `on init && property:ro.debuggable=1  start console`, so flipping it would start
# a serial console service. Not needed now that auth is satisfied by the key.
# Every step is gated: a silent sed/cp miss fails the build instead of shipping a
# recovery whose adb is unusable again.
# `=` and not `:=`: TARGET_RECOVERY_ROOT_OUT does not exist when BoardConfig.mk is
# parsed (build/make/core/Makefile defines it next to the recipe), so a simply
# expanded assignment renders an empty path -- measured 2026-11-26, the first run
# failed with "sed: /prop.default: No such file or directory".
RECOVERY_ADBKEY_PUB := device/samsung/exynos7885-common/recovery/adbkey.pub
BOARD_RECOVERY_IMAGE_PREPARE = \
    sed -i -e 's/^ro\.secure=1$$/ro.secure=0/' \
              -e 's/^ro\.adb\.secure=1$$/ro.adb.secure=0/' \
        $(TARGET_RECOVERY_ROOT_OUT)/prop.default && \
    grep -q '^ro\.adb\.secure=0$$' $(TARGET_RECOVERY_ROOT_OUT)/prop.default && \
    grep -q '^ro\.secure=0$$' $(TARGET_RECOVERY_ROOT_OUT)/prop.default && \
    rm -f $(TARGET_RECOVERY_ROOT_OUT)/adb_keys && \
    cp $(RECOVERY_ADBKEY_PUB) $(TARGET_RECOVERY_ROOT_OUT)/adb_keys && \
    test -s $(TARGET_RECOVERY_ROOT_OUT)/adb_keys && \
    awk 'length($$1) >= 100 { found = 1 } END { exit !found }' \
        $(TARGET_RECOVERY_ROOT_OUT)/adb_keys
