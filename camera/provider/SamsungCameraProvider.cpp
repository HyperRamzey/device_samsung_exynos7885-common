/*
 * Copyright (C) 2021 The LineageOS Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#define LOG_TAG "SamsungCameraProvider@2.5"

#include "SamsungCameraProvider.h"

#include <algorithm>
#include <cinttypes>
#include <climits>
#include <cstdlib>

#include <cutils/properties.h>

using ::android::NO_ERROR;
using ::android::OK;

using ::android::hardware::hidl_string;
using ::android::hardware::hidl_vec;
using ::android::hardware::Void;

/*
 * DERP: ask the camera HAL about the auxiliary rear cameras it implements but never enumerates.
 *
 * What the HAL actually contains (all of this measured on the A30s, SM-A307FN / RF8M834JT4D):
 *
 *   - camera.exynos7904.so publishes 3 cameras. HAL_getNumberOfCameras() walks the vendor device
 *     info rows (getExynosCameraVendorDeviceInfoSize() == 7) and keeps only rows whose
 *     camInfoIndex is <= 19, so rows 50 and 52 are never counted.
 *   - libexynoscamera3.so's getCameraIdInfo() accepts camInfoIndex 0, 1, 2, 20, 23, 50 and 52 and
 *     rejects everything else, and HAL3_camera_device_open() hands atoi(id) straight to it, so a
 *     public camera ID *is* a camInfoIndex. Rows 20/23 have master -1 (logical dual/Bokeh combos,
 *     no sensor of their own); 50 and 52 are real physical rear masters.
 *   - Asking for them works as far as the HAL is concerned. In-process logcat, one provider start:
 *
 *       INFO(HAL_getCameraInfo[632]):in(50) =====
 *       DEBUG(getSensorIdFromFile[931]):Sensor name is 39
 *       INFO(createExynosCameraSensorInfo[504]):sensor ID 39 name S5K4HA
 *
 *     so camInfoIndex 50 is the S5K4HA depth lens and its static info is built without error.
 *   - Kernel and vendor are ready for the lenses too: exynos7904-a30s_camera.dtsi declares
 *     hi1631 and gc5035 with status "okay", the defconfig builds both CIS drivers, and
 *     /vendor/firmware/setfile_{hi1631,gc5035,4ha}.bin are all present. They are never probed
 *     because nothing ever asks the HAL to open them - the Samsung CIS modules probe on open.
 *
 * Why this only probes, and does not publish. The provider links
 * android.hardware.camera.provider@2.4-legacy.so, and on this product that module is
 * vendor/samsung/exynos7885-common/Android.bp's cc_prebuilt_library_shared (srcs:
 * proprietary/vendor/lib/android.hardware.camera.provider@2.4-legacy.so) - it shadows the AOSP
 * source module, so out/target/product/a30s/vendor/lib/ holds Samsung's binary, not our compile
 * (identical md5, no link intermediates). That binary is older than the header we compile against.
 * nm -DC of the installed file has *no* __tree<int symbols at all, i.e. it has no
 * std::set<int> mLegacyCameras member (LegacyCameraProviderImpl_2_4.h:88) even though our header
 * declares one. Every derived-class read of base data is therefore at a wrong offset, and that is
 * exactly what was observed while fixing this:
 *
 *   - isInitFailed() reported "true" on a provider that had just published 3 working cameras, and
 *     an earlier build printed the number 13 for a bool. Both were reads of unrelated bytes.
 *   - mLegacyCameras.size() printed 3 - the element count of the neighbouring SortedVector
 *     mCameraIds - while iterating the same "set" SIGSEGVed at
 *     SamsungCameraProvider::SamsungCameraProvider()+406, fault addr 0x74604b5.
 *   - mLegacyCameras.insert(i) corrupted what the shim really keeps there, and the next thing the
 *     shim did with it faulted inside its own code:
 *     SortedVectorImpl::_indexOrderOf <- SortedVectorImpl::add <-
 *     LegacyCameraProviderImpl_2_4::addDeviceNames, jumping to pc 0x2d000106.
 *
 * addDeviceNames() faults for an ID the HAL *accepted* (50) even before any insert ran, which
 * means its signature has drifted too (getDeviceVersion()/getHidlDeviceName() build the HIDL
 * names it inserts). So registration through this shim is not reachable from a subclass compiled
 * against today's header. What *is* safe, measured twice on device with no crash and no
 * corruption, is a call through mModule->getCameraInfo() - the CameraModule wrapper comes from
 * android.hardware.camera.common@1.0-utils, not from the stale shim. Hence: probe and log, never
 * register. Publishing the aux lenses needs the AOSP-built shim instead of Samsung's prebuilt
 * (drop the cc_prebuilt_library_shared override for this product); until that is done and
 * regression-tested, an ID that the HAL accepts must not be handed to addDeviceNames().
 *
 * The ID list comes from a property, empty by default, i.e. off. It is deliberately not seeded
 * from the compile-time EXTRA_IDS macro, which this product sets to "50" through the
 * exynos7885CameraVars Soong config: an ID that currently destabilises the provider cannot be
 * allowed to arrive by build-time default, and while EXTRA_IDS was live the provider crash-looped
 * on every boot until the ID list was emptied.
 *
 *   setprop persist.vendor.camera.derp_extra_ids 50,52    # probe what the HAL says
 *
 * Every step logs its result, because "the HAL was never asked" and "the HAL refused" looked
 * identical for far too long in this investigation.
 */
static const char kPropDerpExtraIds[] = "persist.vendor.camera.derp_extra_ids";
static const char kPropDerpExtraReg[] = "persist.vendor.camera.derp_extrareg";

static std::vector<int> parseIdList(const char *list) {
    std::vector<int> ids;
    const char *p = list;
    // A token that strtol cannot read must still consume input. Without the skip below, a value
    // like "none" left p pointing at the same character forever and the provider constructor spun
    // at 100% CPU before it ever registered: process state R, no log line past `Loaded "Exynos
    // Camera HAL3" camera module`, and `dumpsys media.camera` reporting "Number of camera devices:
    // 0". Reproduced on device (and the persistent property survives a reboot, so it survived
    // three boots before it was traced) - which is why this parser is now total, and why a bad
    // value can only ever be inert. Host self-test: hm_mod/parse_id_list_selftest.cpp.
    while (p != nullptr && *p != '\0') {
        char *end = nullptr;
        long value = strtol(p, &end, 10);
        if (end == p) {
            p++;  // unparseable character - drop it and keep going
            continue;
        }
        if (value >= 0 && value <= INT32_MAX) {
            ids.push_back(static_cast<int>(value));
        }
        p = end;
        while (*p == ',' || *p == ' ' || *p == '\t' || *p == '\n') {
            p++;
        }
    }
    return ids;
}

SamsungCameraProvider::SamsungCameraProvider() : LegacyCameraProviderImpl_2_5() {
  mExtraIDs.clear();

  char derpExtraIds[PROPERTY_VALUE_MAX] = {0};
  if (property_get(kPropDerpExtraIds, derpExtraIds, nullptr) > 0) {
    for (int id : parseIdList(derpExtraIds)) {
      if (std::find(mExtraIDs.begin(), mExtraIDs.end(), id) == mExtraIDs.end()) {
        mExtraIDs.push_back(id);
      }
    }
  }

  // Only mModule and mExtraIDs are touched here, and nothing is registered. See the block above:
  // the installed provider shim is older than the header it is compiled against, so base-class
  // members (mLegacyCameras, mInitFailed, mNumberOfLegacyCameras) and base methods whose
  // signatures moved (checkCameraVersion, addDeviceNames) are not safe to use from this TU.
  if (mExtraIDs.empty()) {
    ALOGD("DERP: no extra camera IDs requested (%s is empty)", kPropDerpExtraIds);
    return;
  }

  if (mModule == nullptr) {
    ALOGW("DERP: %d extra camera ID(s) requested but the camera module is not loaded",
          static_cast<int>(mExtraIDs.size()));
    return;
  }

  ALOGI("DERP: probing %d extra camera ID(s), none will be registered",
        static_cast<int>(mExtraIDs.size()));

  // Registration is a separate, explicit opt-in. Samsung's prebuilt shim SIGSEGVs inside its own
  // addDeviceNames() for an ID the HAL accepts, because that binary is older than the header it is
  // compiled against (see the block above); an ID listed by the probe property alone therefore
  // stays informational. With the AOSP source shim installed instead - vendor/samsung/
  // exynos7885-common/Android.bp's cc_prebuilt_library_shared entries for provider@2.4-legacy and
  // @2.5-legacy no longer carry prefer: true - the header and the library agree, and setting
  // persist.vendor.camera.derp_extrareg=1 registers the IDs that pass the same two checks the base
  // class applies to its own cameras.
  const bool registerExtras = property_get_int32(kPropDerpExtraReg, 0) != 0;

  for (int i : mExtraIDs) {
    struct camera_info info;
    auto rc = mModule->getCameraInfo(i, &info);

    if (rc != NO_ERROR) {
      ALOGW("DERP: extra ID %d rejected by the HAL: getCameraInfo rc=%d", i, rc);
      continue;
    }

    if (checkCameraVersion(i, info) != OK) {
      // One optional ID must not tear the whole module down, so this one is dropped instead of
      // clearing mModule the way initialize() does for its own cameras.
      ALOGW("DERP: extra ID %d rejected: device_version %#x unsupported", i, info.device_version);
      continue;
    }

    if (!registerExtras) {
      ALOGI("DERP: extra ID %d answered by the HAL (facing=%d device_version=%#x) - not registered"
            " (%s is not 1)",
            i, info.facing, info.device_version, kPropDerpExtraReg);
      continue;
    }

    // Same sequence the base class uses in initialize(): legacy set first, then the status map,
    // then the device names. getCameraIdList() only reports IDs present in mLegacyCameras.
    mLegacyCameras.insert(i);
    char cameraId[16];
    snprintf(cameraId, sizeof(cameraId), "%d", i);
    mCameraStatusMap[std::string(cameraId)] = CAMERA_DEVICE_STATUS_PRESENT;
    addDeviceNames(i);
    ALOGW("DERP: extra ID %d registered (facing=%d device_version=%#x)", i, info.facing,
          info.device_version);
  }
}
