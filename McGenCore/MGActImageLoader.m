//
//  MGActImageLoader.m
//  McGenCore
//

#import "MGActImageLoader.h"
#import "MGGrampsDatabase.h"
#import <ImageIO/ImageIO.h>

const CGFloat MGActImagePreviewPixelSize = 2000;

@implementation MGActImageLoader {
    __weak MGGrampsDatabase *_database;
    NSCache<NSString *, id> *_images;        // "url|taille" → CGImage (ou NSNull : illisible)
    NSCache<NSURL *, NSData *> *_remoteData; // URL distante → contenu téléchargé
    NSMutableDictionary<NSURL *, NSMutableArray *> *_pending;
}

- (instancetype)initWithDatabase:(MGGrampsDatabase *)database
{
    self = [super init];
    if (self) {
        _database = database;
        _images = [[NSCache alloc] init];
        _images.countLimit = 48;
        _remoteData = [[NSCache alloc] init];
        _remoteData.countLimit = 32;
        _pending = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSURL *)URLForMedia:(MGMedia *)media
{
    if (!media.path.length) return nil;
    return [_database resolvedURLForMediaPath:media.path];
}

- (MGMediaAvailability)availabilityOfMedia:(MGMedia *)media
{
    NSURL *url = [self URLForMedia:media];
    if (!url) return MGMediaMissing;
    if (!url.isFileURL) return MGMediaRemote;
    BOOL dir = NO;
    return ([[NSFileManager defaultManager] fileExistsAtPath:url.path isDirectory:&dir] && !dir) ? MGMediaAvailable : MGMediaMissing;
}

static CGImageRef CreateImage(CGImageSourceRef src, CGFloat maxPixelSize)
{
    if (!src || CGImageSourceGetCount(src) == 0) return NULL;
    if (maxPixelSize <= 0) {
        // Pleine résolution, orientation EXIF appliquée : vignette « aussi grande que l'image ».
        NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
        CGFloat w = [props[(id)kCGImagePropertyPixelWidth] doubleValue], h = [props[(id)kCGImagePropertyPixelHeight] doubleValue];
        maxPixelSize = MAX(w, h);
        if (maxPixelSize <= 0) return CGImageSourceCreateImageAtIndex(src, 0, NULL);
    }
    NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                           (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                           (id)kCGImageSourceShouldCacheImmediately: @YES,
                           (id)kCGImageSourceThumbnailMaxPixelSize: @(maxPixelSize)};
    return CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
}

- (CGImageRef)imageForMedia:(MGMedia *)media maxPixelSize:(CGFloat)maxPixelSize
{
    NSURL *url = [self URLForMedia:media];
    if (!url) return NULL;
    NSString *key = [NSString stringWithFormat:@"%@|%g", url.absoluteString, maxPixelSize];
    id cached = [_images objectForKey:key];
    if (cached == [NSNull null]) return NULL;
    if (cached) return (__bridge CGImageRef)cached;

    CGImageSourceRef src = NULL;
    if (url.isFileURL) {
        src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    } else {
        NSData *data = [_remoteData objectForKey:url];
        if (!data) return NULL;   // pas encore chargée : pas de mise en cache de l'échec
        src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    }
    CGImageRef image = CreateImage(src, maxPixelSize);
    if (src) CFRelease(src);
    if (!image) {
        [_images setObject:[NSNull null] forKey:key];
        return NULL;
    }
    // Le cache garde l'image ; l'appelant la reçoit sans la posséder (autorelease).
    id object = CFBridgingRelease(image);
    [_images setObject:object forKey:key];
    return (CGImageRef)CFAutorelease(CFRetain((__bridge CFTypeRef)object));
}

- (void)loadRemoteMedia:(MGMedia *)media completion:(void (^)(BOOL))completion
{
    NSURL *url = [self URLForMedia:media];
    if (!url || url.isFileURL) { completion(url != nil); return; }
    if ([_remoteData objectForKey:url]) { completion(YES); return; }
    NSMutableArray *waiting = _pending[url];
    if (waiting) { [waiting addObject:[completion copy]]; return; }
    _pending[url] = [NSMutableArray arrayWithObject:[completion copy]];
    __weak typeof(self) weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 200;
        BOOL ok = data.length > 0 && !error && status < 400;
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (ok) [strongSelf->_remoteData setObject:data forKey:url];
            NSArray *callbacks = strongSelf->_pending[url];
            [strongSelf->_pending removeObjectForKey:url];
            for (void (^cb)(BOOL) in callbacks) cb(ok);
        });
    }] resume];
}

+ (CGImageRef)copyImage:(CGImageRef)image croppedToRegion:(CGRect)region
{
    if (!image) return NULL;
    CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGRect r = CGRectIntersection(CGRectStandardize(region), CGRectMake(0, 0, 1, 1));
    if (CGRectIsNull(r) || r.size.width <= 0 || r.size.height <= 0
        || (r.origin.x <= 0 && r.origin.y <= 0 && r.size.width >= 1 && r.size.height >= 1)) {
        return CGImageRetain(image);
    }
    CGRect crop = CGRectIntegral(CGRectMake(r.origin.x * w, r.origin.y * h, r.size.width * w, r.size.height * h));
    if (crop.size.width < 1 || crop.size.height < 1) return CGImageRetain(image);
    CGImageRef cropped = CGImageCreateWithImageInRect(image, crop);
    return cropped ?: CGImageRetain(image);
}

- (CGImageRef)copyImageForMediaRef:(MGMediaRef *)ref media:(MGMedia *)media region:(BOOL)region maxPixelSize:(CGFloat)maxPixelSize
{
    CGImageRef image = [self imageForMedia:media maxPixelSize:maxPixelSize];
    if (!image) return NULL;
    if (!region || !ref) return CGImageRetain(image);
    return [MGActImageLoader copyImage:image croppedToRegion:ref.normalizedRegion];
}

- (void)purgeCache
{
    [_images removeAllObjects];
    [_remoteData removeAllObjects];
}

@end
