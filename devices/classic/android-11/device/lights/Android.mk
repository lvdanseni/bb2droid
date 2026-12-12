# Copyright (C) 2008 The Android Open Source Project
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
#
# The QCOM lights HAL module, brought into the device tree because this source
# tree has no hardware/qcom-caf/msm8960/display (the local manifest removes it,
# see .repo/local_manifests/passport.xml). lights.c is the same file as
# hardware/qcom-caf/msm8974/display/liblight/lights.c (kept with its original
# notices); it only writes sysfs and has no platform-dependent code. Two
# changes from that tree's Android.mk: the module name is fixed to
# lights.msm8960 (the hw_get_module("lights") name for this board, what the
# light HAL's hw_get_module call loads; with msm8974's
# lights.$(TARGET_BOARD_PLATFORM) it resolves to the same name on this board),
# and the flags no longer come from the display tree's common.mk, which the
# build never includes for this tree.

LOCAL_PATH := $(call my-dir)
include $(CLEAR_VARS)

LOCAL_SRC_FILES := lights.c
LOCAL_MODULE_RELATIVE_PATH := hw
LOCAL_VENDOR_MODULE := true
LOCAL_SHARED_LIBRARIES := liblog
LOCAL_CFLAGS := -DLOG_TAG=\"qdlights\"
LOCAL_CLANG := true
LOCAL_MODULE := lights.msm8960
LOCAL_MODULE_TAGS := optional

include $(BUILD_SHARED_LIBRARY)
