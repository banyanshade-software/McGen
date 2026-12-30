//
//  MGTreeOpener.m
//  McGen
//

#import "MGTreeOpener.h"
#import "MGCloudStatus.h"
#import "MGTreeInfo.h"

typedef NS_ENUM(NSInteger, MGLockChoice) {
    MGLockChoiceReadOnly,
    MGLockChoiceForce,
    MGLockChoiceCancel,
};

@implementation MGTreeOpener

+ (MGTreeSession *)openTreeAtURL:(NSURL *)directoryURL quiet:(BOOL)quiet
{
    if (![MGGrampsDatabase isGrampsDatabaseDirectory:directoryURL]) {
        if (!quiet) [self alertWithMessage:@"Ce dossier n'est pas une base Gramps."
                               information:@"Choisissez le dossier d'un arbre : il contient les fichiers « sqlite.db » et « database.txt »."];
        return nil;
    }
    NSString *treeName = [MGTreeInfo treeInfoForDirectory:directoryURL].name ?: directoryURL.lastPathComponent;

    // 1. iCloud : ne jamais ouvrir une base incomplète.
    BOOL isCloud = [MGCloudStatus isCloudDirectory:directoryURL];
    if (isCloud && ![self ensureDownloaded:directoryURL treeName:treeName]) return nil;

    // 2. Copies de conflit iCloud : ouverture sans verrou proposée.
    BOOL withoutLock = NO;
    NSArray<NSString *> *conflicts = [MGCloudStatus conflictFilesInDirectory:directoryURL];
    NSArray<NSFileVersion *> *versions = [MGCloudStatus conflictVersionsInDirectory:directoryURL];
    if (versions.count && !conflicts.count) {
        // Version en conflit gardée par iCloud (deux Mac ont enregistré la base) : la garder de côté
        // et continuer avec la version actuelle, ou ouvrir en lecture seule.
        NSFileVersion *other = versions.firstObject;
        NSDate *current = [[NSFileManager defaultManager] attributesOfItemAtPath:[directoryURL URLByAppendingPathComponent:@"sqlite.db"].path error:NULL].fileModificationDate;
        NSString *(^when)(NSDate *) = ^NSString *(NSDate *d) {
            return d ? [NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle] : @"?";
        };
        NSAlert *alert = [[NSAlert alloc] init];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = [NSString stringWithFormat:@"iCloud garde une version en conflit de la base « %@ ».", treeName];
        NSMutableString *info = [NSMutableString string];
        [info appendFormat:@"La base n'est pas verrouillée, mais deux Mac l'ont enregistrée en même temps. iCloud a gardé la version actuelle (modifiée le %@) et met de côté %@ enregistrée le %@",
            when(current), versions.count > 1 ? [NSString stringWithFormat:@"%lu autres versions, la plus récente", (unsigned long)versions.count] : @"une autre version", when(other.modificationDate)];
        if (other.localizedNameOfSavingComputer.length) [info appendFormat:@" sur « %@ »", other.localizedNameOfSavingComputer];
        [info appendString:@".\n\n« Garder la version actuelle » copie l'autre version dans le dossier de la base (sqlite.db.conflit-icloud-…), sans rien perdre, puis ouvre la base normalement."];
        alert.informativeText = info;
        [alert addButtonWithTitle:@"Garder la version actuelle"];
        [alert addButtonWithTitle:@"Ouvrir en lecture seule"];
        [alert addButtonWithTitle:@"Annuler"];
        NSModalResponse r = [alert runModal];
        if (r == NSAlertThirdButtonReturn) return nil;
        if (r == NSAlertSecondButtonReturn) {
            withoutLock = YES;
        } else {
            NSError *error = nil;
            if (![MGCloudStatus keepCurrentVersionInDirectory:directoryURL error:&error]) {
                [[NSAlert alertWithError:error] runModal];
                return nil;
            }
        }
    } else if (conflicts.count || versions.count) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = [NSString stringWithFormat:@"iCloud a créé des copies de conflit dans la base « %@ ».", treeName];
        NSMutableString *info = [NSMutableString stringWithString:@"La base n'est pas verrouillée, mais deux Mac l'ont peut-être modifiée en même temps."];
        if (conflicts.count) [info appendFormat:@"\n\nCopies présentes : %@.", [conflicts componentsJoinedByString:@", "]];
        [info appendString:@"\n\nPar prudence, McGen ne l'ouvre qu'en lecture seule tant que ces copies sont là. Vérifiez-les dans le Finder ou avec Gramps."];
        alert.informativeText = info;
        [alert addButtonWithTitle:@"Ouvrir en lecture seule"];
        [alert addButtonWithTitle:@"Annuler"];
        if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
        withoutLock = YES;
    }

    // 3. Verrou Gramps (posé dès la V0, même en lecture seule).
    MGGrampsLock *lock = nil;
    if (!withoutLock) {
        lock = [[MGGrampsLock alloc] initWithDirectoryURL:directoryURL];
        NSError *error = nil;
        BOOL force = NO;
        while (![lock acquireForcing:force error:&error]) {
            if (error.code != MGGrampsErrorLocked) {
                [[NSAlert alertWithError:error] runModal];
                return nil;
            }
            MGLockChoice choice = [self askAboutLockOwner:error.userInfo[MGLockOwnerKey] treeName:treeName isCloud:isCloud];
            if (choice == MGLockChoiceCancel) return nil;
            if (choice == MGLockChoiceReadOnly) {
                lock = nil;
                break;
            }
            force = YES;
            error = nil;
        }
    }

    // 4. Base SQLite : en écriture si McGen détient le verrou, sinon en lecture seule.
    NSError *error = nil;
    MGGrampsDatabase *db = [[MGGrampsDatabase alloc] initWithDirectoryURL:directoryURL readOnly:(lock == nil) error:&error];
    if (!db) {
        [lock releaseLock];
        if (!quiet) [[NSAlert alertWithError:error] runModal];
        return nil;
    }
    return [[MGTreeSession alloc] initWithDatabase:db lock:lock isCloud:isCloud];
}

+ (MGLockChoice)askAboutLockOwner:(NSString *)owner treeName:(NSString *)treeName isCloud:(BOOL)isCloud
{
    NSAlert *alert = [[NSAlert alloc] init];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = [NSString stringWithFormat:@"La base « %@ » est utilisée par %@.", treeName, owner.length ? owner : @"un autre programme"];
    NSMutableString *info = [NSMutableString string];
    BOOL sameMachine = [MGGrampsLock isLockOwnerOnCurrentMachine:owner];
    if ([owner isEqualToString:[MGGrampsLock currentLockOwner]]) {
        [info appendString:@"Il s'agit peut-être d'un verrou laissé par une session interrompue (Gramps ou McGen). "];
    } else if (!sameMachine) {
        NSRange at = [owner rangeOfString:@"@" options:NSBackwardsSearch];
        NSString *host = at.location == NSNotFound ? owner : [owner substringFromIndex:NSMaxRange(at)];
        [info appendFormat:@"Ce verrou indique la machine « %@ ». Le nom réseau d'un Mac peut changer d'un réseau à l'autre : "
                           @"il peut s'agir de ce Mac ou d'un autre. ", host];
        if (isCloud) [info appendString:@"La base étant sur iCloud Drive, un verrou posé depuis un autre Mac est peut-être encore actif, même s'il paraît ancien. "];
    } else {
        [info appendString:@"Gramps a peut-être cette base ouverte en ce moment. "];
    }
    [info appendString:@"\n\nEn lecture seule, McGen ne pose pas de verrou et ne modifie rien. "
                       @"Forcer le verrou n'est sûr que si aucun autre programme n'utilise la base."];
    alert.informativeText = info;
    [alert addButtonWithTitle:@"Lecture seule"];
    [alert addButtonWithTitle:@"Forcer le verrou"];
    [alert addButtonWithTitle:@"Annuler"];
    switch ([alert runModal]) {
        case NSAlertFirstButtonReturn: return MGLockChoiceReadOnly;
        case NSAlertSecondButtonReturn: return MGLockChoiceForce;
        default: return MGLockChoiceCancel;
    }
}

#pragma mark - Téléchargement iCloud

+ (BOOL)ensureDownloaded:(NSURL *)directoryURL treeName:(NSString *)treeName
{
    MGCloudDownloadState state = [MGCloudStatus downloadStateOfDirectory:directoryURL];
    if (state == MGCloudDownloadStateNotCloud || state == MGCloudDownloadStateCurrent) return YES;

    NSError *error = nil;
    if (![MGCloudStatus startDownloadingDirectory:directoryURL error:&error]) {
        [[NSAlert alertWithError:error] runModal];
        return NO;
    }

    NSWindow *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 420, 120)
                                                 styleMask:NSWindowStyleMaskTitled
                                                   backing:NSBackingStoreBuffered defer:NO];
    panel.title = @"Téléchargement depuis iCloud";
    NSTextField *label = [NSTextField wrappingLabelWithString:
                          [NSString stringWithFormat:@"La base « %@ » n'est pas entièrement présente sur ce Mac. Téléchargement en cours…", treeName]];
    NSProgressIndicator *spinner = [[NSProgressIndicator alloc] init];
    spinner.style = NSProgressIndicatorStyleBar;
    spinner.indeterminate = YES;
    [spinner startAnimation:nil];
    NSButton *cancel = [NSButton buttonWithTitle:@"Annuler" target:NSApp action:@selector(abortModal)];
    cancel.keyEquivalent = @"\e";
    NSStackView *stack = [NSStackView stackViewWithViews:@[label, spinner, cancel]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeTrailing;
    stack.edgeInsets = NSEdgeInsetsMake(16, 20, 16, 20);
    [label.widthAnchor constraintEqualToConstant:380].active = YES;
    [spinner.widthAnchor constraintEqualToAnchor:label.widthAnchor].active = YES;
    panel.contentView = stack;
    [panel center];

    NSTimer *timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        MGCloudDownloadState s = [MGCloudStatus downloadStateOfDirectory:directoryURL];
        if (s == MGCloudDownloadStateCurrent || s == MGCloudDownloadStateNotCloud) [NSApp stopModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
    NSModalResponse response = [NSApp runModalForWindow:panel];
    [timer invalidate];
    [panel orderOut:nil];
    return response == NSModalResponseStop;
}

+ (void)alertWithMessage:(NSString *)message information:(NSString *)information
{
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = information;
    [alert runModal];
}

@end
