//
//  icon_layout_file.m
//  Cyanide
//
//  See icon_layout_file.h.
//

#import "icon_layout_file.h"
#import "icon_layout_backup.h"
#import "../utils/file_access.h"
#import "../kexploit/terminus_sbx.h"
#import <unistd.h>

#ifndef CY_ICON_LAYOUT_ROOT
#define CY_ICON_LAYOUT_ROOT "/private"
#endif
#define IL_MAX_BYTES (8u << 20)

static NSString *il_file(const char *path)
{
    return [@CY_ICON_LAYOUT_ROOT stringByAppendingString:@(path)];
}

static BOOL il_accessible(void)
{
    NSString *folder = il_file(ICONLAYOUT_SAVED).stringByDeletingLastPathComponent;
    return access(folder.fileSystemRepresentation, R_OK | W_OK) == 0 && file_access_opens(folder);
}

BOOL cy_icon_layout_file_ready(void)
{
    if (il_accessible()) return YES;
    (void)file_access_ensure(nil);
    (void)file_access_ensure_path(il_file(ICONLAYOUT_SAVED).stringByDeletingLastPathComponent);
    return il_accessible() || (terminus_sbx_escape(nil) && il_accessible());
}

// A page, the Dock or a folder's page: app names, and dictionaries for widgets,
// gaps and folders. Counts the entries; -1 for anything else.
static NSInteger il_count(id list, int depth)
{
    if (![list isKindOfClass:NSArray.class] || depth > 8) return -1;
    NSInteger count = 0;
    for (id item in list) {
        if ([item isKindOfClass:NSString.class]) { count++; continue; }
        if (![item isKindOfClass:NSDictionary.class]) return -1;
        count++;
        id pages = item[@"iconLists"];
        if (!pages) continue;
        if (![pages isKindOfClass:NSArray.class]) return -1;
        for (id page in pages) {
            NSInteger inside = il_count(page, depth + 1);
            if (inside < 0) return -1;
            count += inside;
        }
    }
    return count;
}

NSString *cy_icon_layout_data_problem(NSData *data)
{
    NSString *wrong = @"This file is not an icon layout.";
    if (!data.length || data.length > IL_MAX_BYTES) return wrong;
    NSDictionary *layout = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![layout isKindOfClass:NSDictionary.class]) return wrong;
    NSArray *pages = layout[@"iconLists"];
    if (![pages isKindOfClass:NSArray.class] || !pages.count) return wrong;
    NSInteger count = layout[@"buttonBar"] ? il_count(layout[@"buttonBar"], 0) : 0;
    if (count < 0) return wrong;
    for (id page in pages) {
        NSInteger inside = il_count(page, 0);
        if (inside < 0) return wrong;
        count += inside;
    }
    return count ? nil : wrong;
}

NSData *cy_icon_layout_file_read(NSString **problem)
{
    NSString *path = il_file(ICONLAYOUT_SAVED);
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:&error];
    if (!data) {
        printf("[ICONS] export: %s\n", error.localizedDescription.UTF8String ?: "unknown");
        BOOL missing = [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError;
        *problem = missing ? @"There is no saved icon layout yet. Turn on Icon Layout Backup and run Cyanide first."
                           : @"The file could not be read.";
        return nil;
    }
    if (cy_icon_layout_data_problem(data)) {
        *problem = @"The saved icon layout is damaged.";
        return nil;
    }
    return data;
}

BOOL cy_icon_layout_file_import(NSData *data, NSString **problem)
{
    NSString *wrong = cy_icon_layout_data_problem(data);
    if (wrong) { *problem = wrong; return NO; }
    NSError *error = nil;
    // SpringBoard has to read it after a restart too.
    BOOL ok = [data writeToFile:il_file(ICONLAYOUT_IMPORTED)
                        options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication
                          error:&error];
    printf("[ICONS] import %lu bytes: %s\n", (unsigned long)data.length, ok ? "ok" : error.localizedDescription.UTF8String ?: "unknown");
    if (!ok) *problem = @"The file could not be written.";
    return ok;
}
