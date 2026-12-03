TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e

INSTALL_TARGET_PROCESSES = catMatch-mobile

NEXUS_VERSION := $(shell awk -F': *' '$$1 == "Version" { print $$2; exit }' control)
NEXUS_PACKAGE_SCHEME ?= $(if $(THEOS_PACKAGE_SCHEME),$(THEOS_PACKAGE_SCHEME),rootful)

ifeq ($(NEXUS_PACKAGE_SCHEME),rootful)
unexport THEOS_PACKAGE_SCHEME
NEXUS_SUFFIX = arm-rootful
else ifeq ($(NEXUS_PACKAGE_SCHEME),rootless)
export THEOS_PACKAGE_SCHEME = rootless
NEXUS_SUFFIX = arm64-rootless
else ifeq ($(NEXUS_PACKAGE_SCHEME),roothide)
export THEOS_PACKAGE_SCHEME = roothide
NEXUS_SUFFIX = arm64e-roothide
else
$(error Unsupported NEXUS_PACKAGE_SCHEME: $(NEXUS_PACKAGE_SCHEME))
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SheepAdFree
SheepAdFree_FILES = Tweak.x
SheepAdFree_FRAMEWORKS = Foundation
SheepAdFree_CFLAGS = -fobjc-arc -w

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 catMatch-mobile || true"
