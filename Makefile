TARGET = iphone:clang:latest:15.0
ARCHS = arm64

INSTALL_TARGET_PROCESSES = catMatch-mobile

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SheepAdFree
SheepAdFree_FILES = Tweak.x vendor/fishhook.c
SheepAdFree_FRAMEWORKS = Foundation
SheepAdFree_CFLAGS = -fobjc-arc -w

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 catMatch-mobile || true"
