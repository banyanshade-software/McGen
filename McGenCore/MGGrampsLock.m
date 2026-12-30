//
//  MGGrampsLock.m
//  McGenCore
//

#import "MGGrampsLock.h"
#import "MGGrampsDatabase.h"
#include <sys/utsname.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>

NSString *const MGLockOwnerKey = @"MGLockOwner";

@implementation MGGrampsLock {
    NSString *_writtenOwner;
    struct stat _writtenStat;
}

static BOOL StatOf(NSURL *url, struct stat *st)
{
    return stat(url.fileSystemRepresentation, st) == 0;
}

- (BOOL)isIntact
{
    if (!self.isHeld) return NO;
    NSURL *url = [MGGrampsLock lockURLForDirectory:self.directoryURL];
    struct stat st;
    if (!StatOf(url, &st)) return NO;
    if (st.st_ino != _writtenStat.st_ino || st.st_dev != _writtenStat.st_dev
        || st.st_mtimespec.tv_sec != _writtenStat.st_mtimespec.tv_sec || st.st_mtimespec.tv_nsec != _writtenStat.st_mtimespec.tv_nsec) return NO;
    return [[MGGrampsLock lockOwnerForDirectory:self.directoryURL] isEqualToString:_writtenOwner];
}

+ (NSString *)lockFileName
{
    return @"lock";
}

+ (NSString *)currentLockOwner
{
    // write_lock_file() de Gramps (hors Windows)
    NSString *user = nil;
    const char *login = getlogin();
    if (login && *login) user = @(login);
    if (!user.length) user = [[NSProcessInfo processInfo] environment][@"USER"];
    if (!user.length) user = @"noUSER";
    struct utsname name;
    NSString *host = (uname(&name) == 0) ? @(name.nodename) : @"";
    return host.length ? [NSString stringWithFormat:@"%@@%@", user, host] : user;
}

+ (NSURL *)lockURLForDirectory:(NSURL *)directoryURL
{
    return [directoryURL URLByAppendingPathComponent:self.lockFileName];
}

+ (NSString *)lockOwnerForDirectory:(NSURL *)directoryURL
{
    NSURL *url = [self lockURLForDirectory:directoryURL];
    if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) return nil;
    NSString *owner = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    owner = [owner stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return owner ?: @"";
}

+ (BOOL)isLockOwnerOnCurrentMachine:(NSString *)owner
{
    NSRange at = [owner rangeOfString:@"@" options:NSBackwardsSearch];
    NSString *host = at.location == NSNotFound ? @"" : [owner substringFromIndex:NSMaxRange(at)];
    NSString *current = [self currentLockOwner];
    NSRange currentAt = [current rangeOfString:@"@" options:NSBackwardsSearch];
    NSString *currentHost = currentAt.location == NSNotFound ? @"" : [current substringFromIndex:NSMaxRange(currentAt)];
    return host.length && [host caseInsensitiveCompare:currentHost] == NSOrderedSame;
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL
{
    self = [super init];
    if (self) _directoryURL = directoryURL;
    return self;
}

- (void)dealloc
{
    [self releaseLock];
}

- (BOOL)isHeld
{
    return _writtenOwner != nil;
}

- (BOOL)acquireForcing:(BOOL)force error:(NSError **)error
{
    if (self.isHeld) return YES;
    NSURL *url = [MGGrampsLock lockURLForDirectory:self.directoryURL];
    NSString *owner = [MGGrampsLock currentLockOwner];
    NSData *data = [owner dataUsingEncoding:NSUTF8StringEncoding];

    // Sans forcer : création exclusive (O_EXCL), pour ne pas écraser un verrou apparu entre-temps.
    int flags = O_WRONLY | O_CREAT | (force ? O_TRUNC : O_EXCL);
    int fd = open(url.fileSystemRepresentation, flags, 0644);
    if (fd < 0) {
        if (errno == EEXIST) {
            NSString *existing = [MGGrampsLock lockOwnerForDirectory:self.directoryURL] ?: @"";
            if (error) *error = [NSError errorWithDomain:MGGrampsErrorDomain code:MGGrampsErrorLocked userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Cette base est utilisée par %@.", existing],
                MGLockOwnerKey: existing}];
        } else if (error) {
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Impossible de poser le verrou : %s", strerror(errno)]}];
        }
        return NO;
    }
    ssize_t written = write(fd, data.bytes, data.length);
    close(fd);
    if (written != (ssize_t)data.length) {
        unlink(url.fileSystemRepresentation);
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:EIO userInfo:@{
            NSLocalizedDescriptionKey: @"Impossible d'écrire le verrou."}];
        return NO;
    }
    _writtenOwner = owner;
    if (!StatOf(url, &_writtenStat)) memset(&_writtenStat, 0, sizeof _writtenStat);
    return YES;
}

- (void)releaseLock
{
    if (!self.isHeld) return;
    // Ne pas retirer un verrou qui aurait été forcé par un autre programme depuis.
    NSString *current = [MGGrampsLock lockOwnerForDirectory:self.directoryURL];
    if ([current isEqualToString:_writtenOwner] && self.isIntact) {
        [[NSFileManager defaultManager] removeItemAtURL:[MGGrampsLock lockURLForDirectory:self.directoryURL] error:NULL];
    }
    _writtenOwner = nil;
}

@end
