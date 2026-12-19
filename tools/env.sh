# Sourced inside WSL (or any Linux) by the scripts in tools/: where Theos,
# its toolchain and the SDKs are.
#
# Each slice uses SDKs of three ages:
#
#   the oldest  (armv7: 5.1, arm64: 7.1) every C library is compiled and
#               configured against it, so a function the slice's first iOS
#               lacks (clock_gettime, openat...) is missing at compile time
#               instead of at launch; tools/check-imports.py looks up the
#               executable's imports in it.
#   a newer one (armv7: 9.3, arm64: 16.5) the Objective-C code (SDL's UIKit
#               back end, the shell). Its newer declarations carry
#               availability attributes, and -Werror=unguarded-availability
#               turns every unguarded use into an error.
#   the link    (armv7: 6.1, arm64: 16.5)
#

export THEOS="${THEOS:-$HOME/theos}"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# armv7 (iOS 5.0 and later):
export RENPY_IOS_SDK_OLD="${RENPY_IOS_SDK_OLD:-$THEOS/sdks/iPhoneOS5.1.sdk}"
export RENPY_IOS_SDK="${RENPY_IOS_SDK:-$THEOS/sdks/iPhoneOS9.3.sdk}"
# The executable is linked against iPhoneOS 6.1, whose armv7 libraries are
# real ones (the 9.3 SDK's are stubs ld takes for the simulator's).
export RENPY_IOS_SDK_LINK="${RENPY_IOS_SDK_LINK:-$THEOS/sdks/iPhoneOS6.1.sdk}"

# arm64 (iOS 7.0 and later): the C libraries against iPhoneOS 7.1, the
# first SDK with arm64, whose libraries are the system's own; the
# Objective-C and the link against the newest, 16.5, so that SDL's code for
# today's devices (scenes, safe areas, fast screens, the pointer) is in.
export RENPY_IOS_SDK_OLD64="${RENPY_IOS_SDK_OLD64:-$THEOS/sdks/iPhoneOS7.1.sdk}"
export RENPY_IOS_SDK64="${RENPY_IOS_SDK64:-$THEOS/sdks/iPhoneOS16.5.sdk}"
export RENPY_IOS_TC="${RENPY_IOS_TC:-$THEOS/toolchain/linux/iphone/bin}"

# Python 3.12 on the build machine: Cython, the frozen modules and the
# bytecode must come from the same minor version as the interpreter.
export RENPY_IOS_HOSTPY="${RENPY_IOS_HOSTPY:-$HOME/.local/share/renpy-ios/host/bin/python3.12}"

# The sources, Theos's objects and the packaging's scratch: on Linux's own
# file system, which is much faster than /mnt/c.
export RENPY_IOS_CACHE="${RENPY_IOS_CACHE:-$HOME/.cache/renpy-ios}"

export RENPY_IOS_JOBS="${RENPY_IOS_JOBS:-$(nproc)}"
