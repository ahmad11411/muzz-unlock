TARGET = iphone:clang:latest:15.0
ARCHS = arm64
DEBUG = 0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = MuzzUnlock
MuzzUnlock_FILES = tweak/MuzzUnlock.m
MuzzUnlock_CFLAGS = -fobjc-arc
MuzzUnlock_FRAMEWORKS = UIKit Foundation
MuzzUnlock_INSTALL_PATH = /usr/lib

include $(THEOS)/makefiles/library.mk

after-all::
	@mkdir -p out
	@find .theos/obj -name 'MuzzUnlock.dylib' -exec cp {} out/ \; 2>/dev/null || true
	@ls -lh out 2>/dev/null || true
