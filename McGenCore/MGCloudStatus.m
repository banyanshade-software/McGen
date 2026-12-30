//
//  MGCloudStatus.m
//  McGenCore
//

#import "MGCloudStatus.h"

@implementation MGCloudStatus

+ (NSArray<NSString *> *)databaseFileNames
{
    return @[@"sqlite.db", @"name.txt", @"database.txt"];
}

static id ResourceValue(NSURL *url, NSURLResourceKey key)
{
    NSURL *fresh = [NSURL fileURLWithPath:url.path];   // pas de cache de valeurs de ressources
    id value = nil;
    [fresh getResourceValue:&value forKey:key error:NULL];
    return value;
}

+ (BOOL)isCloudDirectory:(NSURL *)directoryURL
{
    NSURL *db = [directoryURL URLByAppendingPathComponent:@"sqlite.db"];
    if ([ResourceValue(db, NSURLIsUbiquitousItemKey) boolValue]) return YES;
    if ([ResourceValue(directoryURL, NSURLIsUbiquitousItemKey) boolValue]) return YES;
    NSString *mobileDocuments = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Mobile Documents/"];
    return [directoryURL.path.stringByStandardizingPath hasPrefix:mobileDocuments];
}

+ (MGCloudDownloadState)downloadStateOfFile:(NSURL *)fileURL
{
    if (![ResourceValue(fileURL, NSURLIsUbiquitousItemKey) boolValue]) {
        // Un fichier évincé n'existe localement que sous la forme « .nom.icloud ».
        NSString *placeholder = [NSString stringWithFormat:@".%@.icloud", fileURL.lastPathComponent];
        NSString *placeholderPath = [fileURL.path.stringByDeletingLastPathComponent stringByAppendingPathComponent:placeholder];
        if ([[NSFileManager defaultManager] fileExistsAtPath:placeholderPath]) return MGCloudDownloadStateNotDownloaded;
        return MGCloudDownloadStateNotCloud;
    }
    NSString *status = ResourceValue(fileURL, NSURLUbiquitousItemDownloadingStatusKey);
    if ([status isEqualToString:NSURLUbiquitousItemDownloadingStatusCurrent]) return MGCloudDownloadStateCurrent;
    if ([status isEqualToString:NSURLUbiquitousItemDownloadingStatusDownloaded]) return MGCloudDownloadStateOutdated;
    return MGCloudDownloadStateNotDownloaded;
}

+ (MGCloudDownloadState)downloadStateOfDirectory:(NSURL *)directoryURL
{
    MGCloudDownloadState worst = MGCloudDownloadStateNotCloud;
    for (NSString *name in self.databaseFileNames) {
        MGCloudDownloadState s = [self downloadStateOfFile:[directoryURL URLByAppendingPathComponent:name]];
        if (s > worst) worst = s;
    }
    if (worst == MGCloudDownloadStateNotCloud && [self isCloudDirectory:directoryURL]) {
        return MGCloudDownloadStateCurrent;
    }
    return worst;
}

+ (BOOL)startDownloadingDirectory:(NSURL *)directoryURL error:(NSError **)error
{
    NSMutableArray *names = [self.databaseFileNames mutableCopy];
    [names addObject:@"lock"];
    BOOL ok = YES;
    for (NSString *name in names) {
        NSURL *url = [directoryURL URLByAppendingPathComponent:name];
        MGCloudDownloadState s = [self downloadStateOfFile:url];
        if (s == MGCloudDownloadStateNotDownloaded || s == MGCloudDownloadStateOutdated) {
            NSError *e = nil;
            if (![[NSFileManager defaultManager] startDownloadingUbiquitousItemAtURL:url error:&e]) {
                // « lock » est souvent absent : ce n'est pas une erreur.
                if (![name isEqualToString:@"lock"]) {
                    ok = NO;
                    if (error) *error = e;
                }
            }
        }
    }
    return ok;
}

+ (NSArray<NSString *> *)conflictFilesInDirectory:(NSURL *)directoryURL
{
    // Copies créées par iCloud lors d'un conflit : « sqlite 2.db », « name 2.txt », « lock 2 »…
    static NSRegularExpression *regex;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"^(sqlite|name|database|lock) [0-9]+(\\.db|\\.txt)?$"
                                                          options:0 error:NULL];
    });
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directoryURL.path error:NULL]) {
        if ([regex numberOfMatchesInString:file options:0 range:NSMakeRange(0, file.length)] > 0) {
            [result addObject:file];
        }
    }
    return [result sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

+ (BOOL)hasUnresolvedConflictsInDirectory:(NSURL *)directoryURL
{
    return [ResourceValue([directoryURL URLByAppendingPathComponent:@"sqlite.db"], NSURLUbiquitousItemHasUnresolvedConflictsKey) boolValue];
}

+ (NSArray<NSFileVersion *> *)conflictVersionsInDirectory:(NSURL *)directoryURL
{
    NSArray *versions = [NSFileVersion unresolvedConflictVersionsOfItemAtURL:[directoryURL URLByAppendingPathComponent:@"sqlite.db"]] ?: @[];
    return [versions sortedArrayUsingComparator:^NSComparisonResult(NSFileVersion *a, NSFileVersion *b) {
        return [b.modificationDate compare:a.modificationDate];
    }];
}

+ (NSArray<NSString *> *)keepCurrentVersionInDirectory:(NSURL *)directoryURL error:(NSError **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = @"yyyy-MM-dd-HHmm";
    NSMutableArray *saved = [NSMutableArray array];
    for (NSFileVersion *version in [self conflictVersionsInDirectory:directoryURL]) {
        NSString *base = [@"sqlite.db.conflit-icloud-" stringByAppendingString:[df stringFromDate:version.modificationDate ?: [NSDate date]]];
        NSString *name = base;
        for (NSInteger i = 2; [fm fileExistsAtPath:[directoryURL URLByAppendingPathComponent:name].path]; i++) name = [NSString stringWithFormat:@"%@-%ld", base, (long)i];
        if (![fm copyItemAtURL:version.URL toURL:[directoryURL URLByAppendingPathComponent:name] error:error]) return nil;
        [saved addObject:name];
        version.resolved = YES;
        if (![version removeAndReturnError:error]) return nil;
    }
    return saved;
}

@end
