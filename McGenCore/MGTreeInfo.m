//
//  MGTreeInfo.m
//  McGenCore
//

#import "MGTreeInfo.h"
#import <sqlite3.h>
#import "MGGrampsLock.h"
#import "MGCloudStatus.h"

@interface MGTreeInfo ()
@property (nonatomic, readwrite) NSURL *directoryURL;
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSString *backend;
@property (nonatomic, readwrite, nullable) NSDate *lastModified;
@property (nonatomic, readwrite, nullable) NSString *lockOwner;
@property (nonatomic, readwrite) BOOL cloud;
@property (nonatomic, readwrite) BOOL hasCloudConflict;
@end

@implementation MGTreeInfo

+ (NSString *)suggestedCopyNameFor:(NSString *)name existingNames:(NSArray<NSString *> *)existingNames
{
    NSString *base = [NSString stringWithFormat:@"Copie de %@", name];
    NSString *candidate = base;
    for (NSInteger i = 2; [existingNames containsObject:candidate]; i++) candidate = [NSString stringWithFormat:@"%@ (%ld)", base, (long)i];
    return candidate;
}

static NSError *CopyError(NSString *message)
{
    return [NSError errorWithDomain:@"MGTreeInfo" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

+ (NSURL *)copyTreeAtURL:(NSURL *)source name:(NSString *)name error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *parent = source.URLByDeletingLastPathComponent;
    // find_next_db_dir de Gramps : "%x" % int(time.time()), sans collision.
    long t = (long)[NSDate date].timeIntervalSince1970;
    NSURL *target = nil;
    do {
        target = [parent URLByAppendingPathComponent:[NSString stringWithFormat:@"%lx", t++] isDirectory:YES];
    } while ([fm fileExistsAtPath:target.path]);
    if (![fm createDirectoryAtURL:target withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions: @0700} error:error]) return nil;

    BOOL ok = YES;
    for (NSURL *item in [fm contentsOfDirectoryAtURL:source includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL]) {
        NSString *file = item.lastPathComponent;
        if ([file isEqualToString:@"lock"] || [file isEqualToString:@"name.txt"] || [file hasPrefix:@"sqlite.db-"]) continue;
        NSURL *dest = [target URLByAppendingPathComponent:file];
        if ([file isEqualToString:@"sqlite.db"]) {
            sqlite3 *src = NULL, *dst = NULL;
            ok = sqlite3_open_v2(item.fileSystemRepresentation, &src, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK
              && sqlite3_open(dest.fileSystemRepresentation, &dst) == SQLITE_OK;
            sqlite3_backup *b = ok ? sqlite3_backup_init(dst, "main", src, "main") : NULL;
            ok = b && sqlite3_backup_step(b, -1) == SQLITE_DONE;
            if (b) sqlite3_backup_finish(b);
            sqlite3_close(src);
            sqlite3_close(dst);
            if (!ok && error) *error = CopyError(@"La copie de la base a échoué.");
        } else {
            ok = [fm copyItemAtURL:item toURL:dest error:error];
        }
        if (!ok) break;
    }
    if (ok) ok = [[name stringByAppendingString:@"\n"] writeToURL:[target URLByAppendingPathComponent:@"name.txt"] atomically:YES encoding:NSUTF8StringEncoding error:error];
    if (!ok) {
        [fm removeItemAtURL:target error:NULL];
        return nil;
    }
    return target;
}

static NSString *ReadTrimmed(NSURL *url)
{
    NSString *s = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (instancetype)treeInfoForDirectory:(NSURL *)directoryURL
{
    NSURL *backendURL = [directoryURL URLByAppendingPathComponent:@"database.txt"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:backendURL.path]) return nil;
    MGTreeInfo *info = [[MGTreeInfo alloc] init];
    info.directoryURL = directoryURL;
    NSString *name = ReadTrimmed([directoryURL URLByAppendingPathComponent:@"name.txt"]);
    info.name = name.length ? name : directoryURL.lastPathComponent;
    info.backend = ReadTrimmed(backendURL) ?: @"";
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:[directoryURL URLByAppendingPathComponent:@"sqlite.db"].path error:NULL];
    info.lastModified = attrs.fileModificationDate;
    info.lockOwner = [MGGrampsLock lockOwnerForDirectory:directoryURL];
    info.cloud = [MGCloudStatus isCloudDirectory:directoryURL];
    info.hasCloudConflict = info.cloud && ([MGCloudStatus conflictFilesInDirectory:directoryURL].count > 0
                                           || [MGCloudStatus hasUnresolvedConflictsInDirectory:directoryURL]);
    return info;
}

+ (NSArray<MGTreeInfo *> *)treesInDirectory:(NSURL *)databasesDirectoryURL
{
    NSMutableArray *trees = [NSMutableArray array];
    NSArray<NSURL *> *children = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:databasesDirectoryURL
                                                               includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                                                  options:NSDirectoryEnumerationSkipsHiddenFiles
                                                                                    error:NULL];
    for (NSURL *child in children) {
        NSNumber *isDir = nil;
        [child getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:NULL];
        if (!isDir.boolValue) continue;
        MGTreeInfo *info = [self treeInfoForDirectory:child];
        if (info) [trees addObject:info];
    }
    [trees sortUsingComparator:^NSComparisonResult(MGTreeInfo *a, MGTreeInfo *b) {
        return [a.name localizedStandardCompare:b.name];
    }];
    return trees;
}

- (BOOL)isSupportedBackend
{
    return [self.backend isEqualToString:@"sqlite"];
}

- (NSString *)description
{
    return [NSString stringWithFormat:@"<MGTreeInfo %@ %@%@>", self.name, self.directoryURL.lastPathComponent,
            self.lockOwner ? [@" verrouillé par " stringByAppendingString:self.lockOwner] : @""];
}

@end
