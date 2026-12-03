TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
include $(THEOS)/makefiles/common.mk

TWEAK_NAME := SheepAdFree
SheepAdFree_FILES := Tweak.x
SheepAdFree_FRAMEWORKS := Foundation
SheepAdFree_LDFLAGS := -lsubstrate

include $(THEOS_MAKE_PATH)/tweak.mk
