#!/bin/env python3
#
# Copyright (C) 2021 The LineageOS Open Source Project
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import common

# ---------------------------------------------------------------------------
# GApps variant guard (issue #15)
#
# The system image is a system-as-root image: mounting the system block
# device gives the Android tree under <mount>/system, and product/ lives at
# <mount>/system/product.  There is no separate product or system_ext
# partition (board_config.mk maps both into the system image), so a clean zip
# and a GApps zip are indistinguishable to the installer by anything except
# their payload.  Installing a clean zip over a GApps system rewrites the
# system partition with block_image_update and silently deletes
# GmsCore/GSF/Phonesky.
#
# This file therefore emits a runtime guard into every non-GApps full OTA:
#
#   * build time: the target-files payload is scanned for files that only the
#     GApps product installs.  If they are present this *is* the GApps zip and
#     no guard is emitted, because a GApps device installing the GApps zip is
#     the normal, correct flow;
#   * install time: the generated script mounts the installed system read-only
#     on a private mount point and aborts before anything is written when a
#     GApps marker is found.
#
# Marker evidence (2026-12-10, images reconstructed from the shipped OTA
# payloads): the GApps v12.13 system image contains
# system/product/etc/permissions/privapp-permissions-google-product.xml
# (29,572 B) and .../com.google.android.dialer.support.xml (610 B); the clean
# v12.14 image contains neither.  system/product/etc/sysconfig/google.xml is
# NOT a usable marker: the base ROM ships the same file (same sha1) in both
# images.

SYSTEM_DEVICE = "/dev/block/platform/13500000.dwmmc0/by-name/system"
GUARD_MOUNT = "/tmp/derp_variant_guard"

# GApps-only files, checked inside the installed system.  The <mount>/system/
# paths are the layout of every image this device ships; the <mount>/ paths
# are a fallback for a non-system-as-root layout.  A missing file makes
# read_file() return "" (updater install.cpp ReadFileFn), it does not abort.
GAPPS_RUNTIME_MARKERS = (
  GUARD_MOUNT + "/system/product/etc/permissions/privapp-permissions-google-product.xml",
  GUARD_MOUNT + "/product/etc/permissions/privapp-permissions-google-product.xml",
  GUARD_MOUNT + "/system/product/etc/permissions/com.google.android.dialer.support.xml",
  GUARD_MOUNT + "/product/etc/permissions/com.google.android.dialer.support.xml",
)

# Basenames that only the GApps product puts into a target-files payload.
GAPPS_PAYLOAD_MARKERS = frozenset((
  "privapp-permissions-google-product.xml",
  "privapp-permissions-google-system-ext.xml",
  "com.google.android.dialer.support.xml",
  "google-hiddenapi-package-allowlist.xml",
))


def PayloadHasGApps(input_zip):
  """Return True if the target-files payload ships the GApps product.

  On an unknown or unreadable payload, return True: that keeps the guard out
  of a possibly-GApps zip, and a missing guard only leaves the original bug
  in place, while a guard wrongly emitted into the GApps zip would make GApps
  devices unable to install their own updates.
  """
  if input_zip is None:
    return True
  try:
    names = input_zip.namelist()
  except Exception:
    return True
  if not any(name.startswith("SYSTEM/") for name in names):
    return True
  basenames = set(name.rsplit("/", 1)[-1] for name in names)
  return not GAPPS_PAYLOAD_MARKERS.isdisjoint(basenames)


def FullOTA_InstallBegin(info):
  """Refuse to install a non-GApps package over a system that has GApps."""
  if PayloadHasGApps(info.input_zip):
    return

  info.script.Print("Checking the installed system for GApps...")

  read_markers = " + ".join('read_file("%s")' % marker
                            for marker in GAPPS_RUNTIME_MARKERS)
  guard = "\n".join((
    'if is_mounted("%(mnt)s") then unmount("%(mnt)s"); endif;' % {"mnt": GUARD_MOUNT},
    'ifelse(mount("erofs", "EMMC", "%(dev)s", "%(mnt)s", "ro") == "",'
    ' ui_print("WARNING: could not mount the installed system; the GApps variant check is skipped"), "");'
    % {"dev": SYSTEM_DEVICE, "mnt": GUARD_MOUNT},
    'if is_mounted("%(mnt)s") then' % {"mnt": GUARD_MOUNT},
    '  ifelse((%s) == "",' % read_markers,
    '    (ui_print("No GApps detected; continuing with this non-GApps package");',
    '     unmount("%(mnt)s")),' % {"mnt": GUARD_MOUNT},
    '    (ui_print("This is the non-GApps crDroid package, but the installed system has GApps.");',
    '     ui_print("Installing it would remove GmsCore, Phonesky and the Google services.");',
    '     ui_print("Download the matching a30s_gapps zip from the release page and install that.");',
    '     unmount("%(mnt)s");' % {"mnt": GUARD_MOUNT},
    '     abort("GApps detected: install the matching a30s_gapps zip instead. Nothing has been written.")));',
    'endif;',
  ))
  info.script.AppendExtra(guard)


def FullOTA_InstallEnd(info):
  OTA_InstallEnd(info)
  return

def IncrementalOTA_InstallEnd(info):
  info.input_zip = info.target_zip
  OTA_InstallEnd(info)
  return

def AddImage(info, dir, basename, dest):
  data = info.input_zip.read(dir + "/" + basename)
  common.ZipWriteStr(info.output_zip, basename, data)

  info.script.Print("Patching {} image unconditionally...".format(dest.split('/')[-1]))
  info.script.AppendExtra('package_extract_file("%s", "%s");' % (basename, dest))

def AddFlash(info, basename, dest):
  info.script.Print("Patching {} image unconditionally...".format(dest.split('/')[-1]))
  info.script.AppendExtra('package_extract_file("%s", "%s");' % (basename, dest))

def OTA_InstallEnd(info):
  AddImage(info, "RADIO", "dtb.img", "/dev/block/by-name/dtb")
  AddImage(info, "IMAGES", "dtbo.img", "/dev/block/by-name/dtbo")
  # Do NOT flash recovery in the OTA: OrangeFox is the retained recovery
    # (AOSP recovery is non-booting on this device). AddFlash(info, "recovery.img",
    # "/dev/block/by-name/recovery")
  return
