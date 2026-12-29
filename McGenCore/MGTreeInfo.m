//
//  MGTreeInfo.m
//  McGenCore
//

#import "MGTreeInfo.h"
#import "MGGrampsLock.h"
#import "MGCloudStatus.h"

@interface MGTreeInfo ()
@property (nonatomic, readwrite) NSURL *directoryURL;
@property (nonatomic, readwrite) NSString *name;
@property (nonatomic, readwrite) NSString *backend;
@property (nonatomic, readwrite, nullable) NSDate *lastModified;
@property (nonatomic, readwrite, nullable) NSString *lockOwner;
@property (nonatomic, readwrite) BOOL cloud;
@end

@implementation MGTreeInfo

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
