TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e

INSTALL_TARGET_PROCESSES = catMatch-mobile

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SheepMatchAdFree
SheepMatchAdFree_FILES = Tweak.x
SheepMatchAdFree_FRAMEWORKS = Foundation
SheepMatchAdFree_CFLAGS = -fobjc-arc -w
SheepMatchAdFree_LDFLAGS = -Wl,-install_name,@rpath/SheepMatchAdFree.dylib -L$(THEOS)/lib -lsubstrate
SheepMatchAdFree_INSTALL_PATH = /usr/lib/TweakInject

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 catMatch-mobile || true"
