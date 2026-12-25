#pragma once
#include <CoreServices/CoreServices.h>

// kLSSharedFileListItemLast is a sentinel, not a retainable object.
// Keep it in C so Swift ARC never attempts to retain the position.
static inline bool KCAppendLoginItem(LSSharedFileListRef _Nonnull list, CFURLRef _Nonnull url) {
    LSSharedFileListItemRef item = LSSharedFileListInsertItemURL(
        list, kLSSharedFileListItemLast, NULL, NULL, url, NULL, NULL);
    if (!item) return false;
    CFRelease(item);
    return true;
}
