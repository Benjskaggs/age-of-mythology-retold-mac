// one_icon: keep the game itself out of the Dock, because the launcher app is already there for it.
//
// Wine turns every program that opens a window into a normal Mac app with its own Dock icon. For
// AoMRT_s.exe only, this library (loaded with DYLD_INSERT_LIBRARIES) makes it an "accessory" app:
// the same windows and focus, but no Dock icon. Other programs, such as Steam, are left alone.
//
// Build: clang -arch x86_64 -O2 -fobjc-arc -dynamiclib -o one_icon.dylib one_icon.m
#import <objc/runtime.h>
#import <objc/message.h>
#include <crt_externs.h>
#include <dlfcn.h>
#include <string.h>

enum { Regular = 0, Accessory = 1 };          // NSApplicationActivationPolicy
static IMP real_set, real_get;
static signed char wants_regular;

static signed char set_policy(id self, SEL _cmd, long policy)
{
    wants_regular = policy == Regular;
    return ((signed char (*)(id, SEL, long))real_set)(self, _cmd, wants_regular ? Accessory : policy);
}

// Wine checks this before each window it shows; tell it what it asked for, so it does not ask again
static long get_policy(id self, SEL _cmd)
{
    long p = ((long (*)(id, SEL))real_get)(self, _cmd);
    return wants_regular && p == Accessory ? Regular : p;
}

__attribute__((constructor)) static void install(void)
{
    int game = 0, argc = *_NSGetArgc(); char **argv = *_NSGetArgv();
    for (int i = 0; i < argc && i < 3; i++) if (argv[i] && strstr(argv[i], "AoMRT_s.exe")) game = 1;
    if (!game || !dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY)) return;
    Class c = objc_getClass("NSApplication");
    Method set = class_getInstanceMethod(c, sel_registerName("setActivationPolicy:"));
    Method get = class_getInstanceMethod(c, sel_registerName("activationPolicy"));
    if (!set || !get) return;
    real_get = method_setImplementation(get, (IMP)get_policy);
    real_set = method_setImplementation(set, (IMP)set_policy);
}
