// notch_fix: keep Wine's fullscreen game out from under the MacBook camera notch.
//
// macOS has a per-app "Scale to fit below built-in camera" mode, switched on by the Info.plist key
// NSPrefersDisplaySafeAreaCompatibilityMode. Wine runs as a bare executable with no Info.plist, so
// this library (loaded with DYLD_INSERT_LIBRARIES) makes the main bundle report that key as YES.
// macOS then fits the whole app below the notch and maps the mouse to match.
// Set RETOLD_NOTCH=0 to disable.
//
// NOT USED: the game kept closing itself with this loaded. fix/notch.swift replaced it.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

static NSString *const kKey = @"NSPrefersDisplaySafeAreaCompatibilityMode";
static IMP orig_info, orig_obj;

static NSDictionary *patched_info(NSBundle *self, SEL _cmd)
{
    NSDictionary *d = ((NSDictionary *(*)(id, SEL))orig_info)(self, _cmd);
    if (self != [NSBundle mainBundle]) return d;
    static NSDictionary *cached;
    if (!cached) {
        NSMutableDictionary *m = d ? [d mutableCopy] : [NSMutableDictionary new];
        m[kKey] = @YES;
        cached = [m copy];
    }
    return cached;
}

static id patched_obj(NSBundle *self, SEL _cmd, NSString *key)
{
    if ([key isEqualToString:kKey] && self == [NSBundle mainBundle]) return @YES;
    return ((id (*)(id, SEL, NSString *))orig_obj)(self, _cmd, key);
}

__attribute__((constructor)) static void install(void)
{
    const char *e = getenv("RETOLD_NOTCH");
    if (e && !strcmp(e, "0")) return;
    if (!strcmp(getprogname(), "wineserver")) return;
    Class c = [NSBundle class];
    orig_info = method_setImplementation(class_getInstanceMethod(c, @selector(infoDictionary)), (IMP)patched_info);
    orig_obj = method_setImplementation(class_getInstanceMethod(c, @selector(objectForInfoDictionaryKey:)), (IMP)patched_obj);
    // CoreFoundation readers go through CFBundle's own dictionary; add the key there too
    CFMutableDictionaryRef cf = (CFMutableDictionaryRef)CFBundleGetInfoDictionary(CFBundleGetMainBundle());
    if (cf) CFDictionarySetValue(cf, (__bridge CFStringRef)kKey, kCFBooleanTrue);
}
