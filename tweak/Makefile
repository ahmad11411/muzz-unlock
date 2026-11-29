TARGET = iphone:clang:latest:15.0
ARCHS = arm64
DEBUG = 0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = MZDumper
MZDumper_FILES = MZDumper.m
MZDumper_CFLAGS = -fobjc-arc -DDUMP_HOST='"http://192.168.1.50:8080"'
MZDumper_FRAMEWORKS = Foundation
include $(THEOS)/makefiles/library.mk

LIBRARY_NAME = PinningBypass
PinningBypass_FILES = PinningBypass.m
PinningBypass_CFLAGS = -fobjc-arc
PinningBypass_FRAMEWORKS = Foundation Security
include $(THEOS)/makefiles/library.mk
