TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e

INSTALL_TARGET_PROCESSES = catMatch-mobile

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SheepMatchAdFree
SheepMatchAdFree_FILES = Tweak.x vendor/fishhook.c
SheepMatchAdFree_FRAMEWORKS = Foundation
SheepMatchAdFree_CFLAGS = -fobjc-arc -w -I$(THEOS_PROJECT_DIR)/vendor
SheepMatchAdFree_INSTALL_PATH = /usr/lib/TweakInject

include $(THEOS_MAKE_PATH)/tweak.mk

# 打包前修正 dylib 的 install_name / 依赖 / 签名
after-stage::
	@if [ -n "$(_THEOS_STAGING_DIR)" ]; then \
		find "$(_THEOS_STAGING_DIR)" -name '*.dylib' -print0 | \
		while IFS= read -r -d '' d; do \
			bash "$(THEOS_PROJECT_DIR)/.github/scripts/fix-dylib.sh" "$$d"; \
		done; \
	fi

after-install::
	install.exec "killall -9 catMatch-mobile || true"
