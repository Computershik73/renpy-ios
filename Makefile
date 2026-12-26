# Ren'Py for iOS 5 and later, built with Theos.
#
#   bash tools/build.sh      the sources, what Theos needs made first
#                            (tools/prepare.mk), then `make package` here
#
# Two slices, one fat app:
#
#   armv7  iOS 5.0 and later: every 32-bit device, from the iPhone 3GS and
#          the iPad 1 to the iPhone 5c and the iPad 4 (iOS 5.0 - 10.3.3)
#   arm64  iOS 7.0 and later: every 64-bit device, the iPhone 5s on, up to
#          today's iOS (arm64e devices run arm64 code)
#
# Each slice has three SDKs (tools/env.sh): SDK_C, the oldest with its cpu,
# which every C library is compiled against so that what its first iOS
# lacks does not compile; SDK_UI, newer, for the Objective-C, checked with
# -Werror=unguarded-availability; SDK_LINK, for the link.
#
# The libraries are Theos static libraries (theos/*.mk), linked into the app
# by path. `make package` makes the rootful deb, and tools/package.sh, after
# it, the rootless deb and the ipa:
#
#   build/ru.computershik.renpy_<v>_iphoneos-arm.deb     jailbroken iOS 5 to
#       14 (rootful: /Applications/RenPy.app), both slices
#   build/ru.computershik.renpy_<v>_iphoneos-arm64.deb   rootless jailbreaks,
#       iOS 15 and later (/var/jb/Applications/RenPy.app), arm64
#   build/RenPy.ipa                                      both slices, for
#       TrollStore, AppSync or a signing service
#
# Every binary is pseudo-signed by ldid with two CodeDirectories -- SHA-1 in
# slot 0, which iOS 5 to 10 read, and SHA-256 beside it, which iOS 11 and
# later prefer and iOS 15 and later require -- and its entitlements in both
# XML and DER (iOS 15 and later read the DER). tools/check-signature.py
# checks every slice of every package's binary for all of it.

export THEOS ?= $(HOME)/theos

# 7.1 is the base SDK only for what Theos adds by itself (the private
# frameworks' search paths): its libraries are the system's own for both
# slices, where 9.3's are stubs ld takes for the simulator's. Every
# instance names the SDK it is compiled and linked against.
TARGET := iphone:clang:7.1:5.0
ARCHS := armv7 arm64

# Third-party code warns; warnings are not errors here.
GO_EASY_ON_ME := 1
FINALPACKAGE ?= 1

# Theos's objects, staging and the like on Linux's file system: faster than
# /mnt/c, and dpkg-deb takes no package tree whose modes are /mnt/c's 777.
RENPY_IOS_CACHE ?= $(HOME)/.cache/renpy-ios
export _THEOS_LOCAL_DATA_DIR := $(RENPY_IOS_CACHE)/theos
export THEOS_STAGING_DIR := $(_THEOS_LOCAL_DATA_DIR)/_
THEOS_PACKAGE_DIR := $(CURDIR)/build

# The version stage.py counted (Info.plist has the same).
PACKAGE_VERSION := $(shell cat build/stage/version 2>/dev/null)

include $(THEOS)/makefiles/common.mk

# Plain C and Objective-C against Apple's SDKs: none of Theos's headers or
# its prefix header (Foundation and UIKit in every Objective-C file, and
# directories named as the SDK's frameworks ahead of the SDK's).
_THEOS_INTERNAL_IFLAGS_C = -iquote $(THEOS_PROJECT_DIR)

# Nor its search paths (-F and -L): the base SDK's private frameworks, and
# its own and its vendors' libraries. The private IOSurface.framework of
# 7.1's, which has no headers, stood before 16.5's public one, and SDL's
# UIKit code could not find <IOSurface/IOSurfaceRef.h>.
_THEOS_INTERNAL_SEARCHPATHS :=

include build/theos/sources.mk

# Stripped: the app (a final build's), not the static libraries, whose
# objects the toolchain's strip can't edit without an ld it lacks, and which
# the link strips anyway (-dead_strip, then the app's own strip).
_RENPY_TARGET_STRIP := $(TARGET_STRIP)
TARGET_STRIP = $(if $(filter library,$(_THEOS_CURRENT_TYPE)),:,$(_RENPY_TARGET_STRIP))

# ---------------------------------------------------------------------------
# The slices' SDKs (tools/env.sh), and the flags every C library starts with.

RENPY_IOS_SDK_OLD ?= $(THEOS)/sdks/iPhoneOS5.1.sdk
RENPY_IOS_SDK ?= $(THEOS)/sdks/iPhoneOS9.3.sdk
RENPY_IOS_SDK_LINK ?= $(THEOS)/sdks/iPhoneOS6.1.sdk
RENPY_IOS_SDK_OLD64 ?= $(THEOS)/sdks/iPhoneOS7.1.sdk
RENPY_IOS_SDK64 ?= $(THEOS)/sdks/iPhoneOS16.5.sdk
TC := $(THEOS)/toolchain/linux/iphone/bin

SDK_C_armv7 = $(RENPY_IOS_SDK_OLD)
SDK_UI_armv7 = $(RENPY_IOS_SDK)
SDK_LINK_armv7 = $(RENPY_IOS_SDK_LINK)
SDK_C_arm64 = $(RENPY_IOS_SDK_OLD64)
SDK_UI_arm64 = $(RENPY_IOS_SDK64)
SDK_LINK_arm64 = $(RENPY_IOS_SDK64)

SDK_C = $(SDK_C_$(THEOS_CURRENT_ARCH))
SDK_UI = $(SDK_UI_$(THEOS_CURRENT_ARCH))
SDK_LINK = $(SDK_LINK_$(THEOS_CURRENT_ARCH))

# Theos says iOS 5.0 for both slices; arm64 starts at 7.0.
SLICE_TARGET_armv7 = -target armv7-apple-ios5.0 -mfpu=neon
SLICE_TARGET_arm64 = -target arm64-apple-ios7.0
SLICE_TARGET = $(SLICE_TARGET_$(THEOS_CURRENT_ARCH))
SLICE_CFLAGS = $(SLICE_TARGET) -isysroot $(SDK_C) -gdwarf-2

# ---------------------------------------------------------------------------
# The libraries.

include theos/libz.mk
include theos/libbz2.mk
include theos/libpng16.mk
include theos/libjpeg.mk
include theos/libwebp.mk
include theos/libavif.mk
include theos/libbrotli.mk
include theos/libfreetype.mk
include theos/libfribidi.mk
include theos/libharfbuzz.mk
include theos/libSDL3.mk
include theos/libSDL3_image.mk
include theos/libsqlite3.mk
include theos/libassimp.mk
include theos/libpython3_12.mk
include theos/librenpy.mk

# ---------------------------------------------------------------------------
# The app: RenPy, one fat executable with everything linked in (as
# renpy-build and renpy-w10m do it), and its bundle.

APPLICATION_NAME = RenPy
RenPy_FILES = app/shell/shell.m app/shell/video.m app/shell/compat.c
RenPy_USE_MODULES = 0
RenPy_CFLAGS = $(SLICE_CFLAGS) -isysroot $(SDK_UI) -O2 \
	-Werror=unguarded-availability -Werror=implicit-function-declaration -Wno-deprecated-declarations \
	-Ibuild/python/$(THEOS_CURRENT_ARCH) -I$(SRC_python)/Include -I$(SRC_sdl3)/include \
	-Iconfig/assimp -I$(SRC_assimp)/include
app/shell/shell.m_CFLAGS = -fobjc-arc -Ibuild/$(THEOS_CURRENT_ARCH)/include
app/shell/video.m_CFLAGS = -fobjc-arc -Ibuild/$(THEOS_CURRENT_ARCH)/include

# Theos's static libraries are in this slice's object directory; OpenSSL,
# libffi, xz, dav1d and FFmpeg in build/<slice>/lib (tools/prepare.mk).
THEOS_LIB = $(THEOS_OBJ_DIR)/$(1).a
NATIVE_LIB = build/$(THEOS_CURRENT_ARCH)/lib/$(1).a

RenPy_LDFLAGS = $(SLICE_TARGET) -isysroot $(SDK_LINK) \
	-Wl,-dead_strip -Wl,-headerpad_max_install_names \
	$(call THEOS_LIB,librenpy) $(call THEOS_LIB,libpython3_12) \
	$(call THEOS_LIB,libSDL3_image) $(call THEOS_LIB,libSDL3) \
	$(foreach l,libavformat libavcodec libswscale libswresample libavutil,$(call NATIVE_LIB,$(l))) \
	$(foreach l,libassimp libharfbuzz libfreetype libfribidi libpng16 libjpeg libwebp libavif libbrotli libbz2 libz,$(call THEOS_LIB,$(l))) \
	$(foreach l,libdav1d libssl libcrypto libffi liblzma,$(call NATIVE_LIB,$(l))) \
	$(call THEOS_LIB,libsqlite3) \
	-lc++ -lobjc \
	-framework CoreFoundation -framework Foundation -framework UIKit \
	-framework CoreGraphics -framework QuartzCore -framework OpenGLES \
	-framework AudioToolbox -framework CoreAudio -framework AVFoundation \
	-framework CoreVideo -framework CoreMedia \
	-L$(THEOS)/vendor/lib \
	$(RenPy_LDFLAGS_$(THEOS_CURRENT_ARCH))

# The libraries first, then what re-exports them, so that a symbol is bound
# to the library that has it (see -no_implicit_dylibs below). Theos links
# every iphone instance with its libroot, a static library (vendor/lib):
# nothing of it is taken, as nothing here calls it.
RenPy_FRAMEWORKS =

# armv7 links against the iOS 6.1 SDK, whose armv7 libraries are the
# system's own: the 9.3 SDK has only stubs, which ld takes for the
# simulator's. An executable for iOS 5 starts at crt1.3.1.o, which ld picks
# by name only with its default start files. What SDL uses on iOS 7 and 8
# only, behind a runtime check, and 6.1 does not have: weak references,
# looked up when the app starts and left NULL on an older system.
RenPy_LDFLAGS_armv7 = -nostartfiles $(SDK_LINK)/usr/lib/crt1.3.1.o \
	-Wl,-U,_kEAGLColorFormatSRGBA8 \
	-Wl,-U,_glBlitFramebuffer \
	-Wl,-U,_glInvalidateFramebuffer \
	-Wl,-U,_glRenderbufferStorageMultisample \
	'-Wl,-U,_OBJC_CLASS_$$_UIAlertController' \
	'-Wl,-U,_OBJC_CLASS_$$_UIAlertAction' \
	'-Wl,-U,_OBJC_CLASS_$$_UIKeyCommand' \
	-Wl,-U,_UIKeyInputUpArrow \
	-Wl,-U,_UIKeyInputDownArrow \
	-Wl,-U,_UIKeyInputLeftArrow \
	-Wl,-U,_UIKeyInputRightArrow \
	-Wl,-U,_UIKeyInputEscape

# SDL's arm64 build takes keyboards and mice through GameController
# (GCKeyboard, GCMouse: iOS 14), weakly: on iOS 7 to 13 they are not there.
# Symbols stay bound to the frameworks named here, not to the ones they
# re-export: AVFoundation's AVFAudio, which ld would load by itself, is iOS
# 9's, and an app that loads it does not start on iOS 7 or 8.
RenPy_LDFLAGS_arm64 = -weak_framework GameController -Wl,-no_implicit_dylibs

# The deb's entitlements: out of the sandbox, where a jailbroken device
# runs the app (tools/package.sh signs the ipa's and the rootless one's).
RenPy_CODESIGN_FLAGS = -Sapp/entitlements-deb.plist

# Everything in the bundle but the executable: Python's library and Ren'Py
# as bytecode, renpy/common, the launcher, the games, Info.plist
# (build/stage), the icons and launch images (build/art).
RenPy_RESOURCE_DIRS = build/stage/RenPy.app build/art/icons build/art/launch

include $(THEOS_MAKE_PATH)/library.mk
include $(THEOS_MAKE_PATH)/application.mk

# Theos relinks a slice's executable when its own objects change, not the
# libraries named in its LDFLAGS: a change in Ren'Py's Cython modules or in
# Python left the app as it was.
ifneq ($(THEOS_CURRENT_ARCH),)
$(THEOS_OBJ_DIR)/RenPy.app/RenPy: $(filter %.a,$(RenPy_LDFLAGS))
endif

# Files on /mnt/c all look executable to Linux: the package's tree is 644
# and 755, its executable and postinst 755.
after-stage::
	@find "$(THEOS_STAGING_DIR)" -type d -exec chmod 755 {} +
	@find "$(THEOS_STAGING_DIR)" -type f -exec chmod 644 {} +
	@chmod 755 "$(THEOS_STAGING_DIR)/Applications/RenPy.app/RenPy"

# DEBIAN, which Theos copies from layout/ (on /mnt/c: 777) and writes the
# control file into just before this: 755, its scripts 755, control 644.
before-package::
	@chmod 755 "$(THEOS_STAGING_DIR)/DEBIAN" "$(THEOS_STAGING_DIR)"/DEBIAN/post*
	@chmod 644 "$(THEOS_STAGING_DIR)/DEBIAN/control"

# The rootless deb and the ipa, from the staged app; the checks.
after-package::
	@bash tools/package.sh "$(THEOS_STAGING_DIR)" "$(PACKAGE_VERSION)"
