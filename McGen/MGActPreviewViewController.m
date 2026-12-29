//
//  MGActPreviewViewController.m
//  McGen
//

#import "MGActPreviewViewController.h"

static const CGFloat MGPreviewMaxWidth = 480;
static const CGFloat MGPreviewMaxHeight = 360;

@interface MGActPreviewViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, readwrite) MGActReference *reference;
@property (nonatomic, strong) NSStackView *stack;
@property (nonatomic, strong, nullable) NSView *bodyView;
@property (nonatomic, strong, nullable) NSLayoutConstraint *widthConstraint;
@end

@implementation MGActPreviewViewController

- (instancetype)initWithSession:(MGTreeSession *)session reference:(MGActReference *)reference
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _reference = reference;
    }
    return self;
}

+ (NSString *)excerptOfText:(NSString *)text maxLines:(NSUInteger)maxLines
{
    NSArray *lines = [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    if (lines.count <= maxLines) return text;
    return [[[lines subarrayWithRange:NSMakeRange(0, maxLines)] componentsJoinedByString:@"\n"] stringByAppendingString:@"\n…"];
}

- (NSTextField *)label:(NSString *)text font:(NSFont *)font color:(NSColor *)color
{
    NSTextField *f = [NSTextField wrappingLabelWithString:text];
    f.font = font;
    f.textColor = color;
    f.preferredMaxLayoutWidth = MGPreviewMaxWidth;
    f.selectable = NO;
    return f;
}

- (void)loadView
{
    NSStackView *stack = [[NSStackView alloc] init];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 4;
    stack.edgeInsets = NSEdgeInsetsMake(10, 12, 10, 12);
    self.stack = stack;

    NSArray *header = [self.reference headerLinesWithSession:self.session];
    [header enumerateObjectsUsingBlock:^(NSString *line, NSUInteger i, BOOL *stop) {
        [stack addArrangedSubview:[self label:line
                                         font:i == 0 ? [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold] : [NSFont systemFontOfSize:11]
                                        color:i == 0 ? [NSColor labelColor] : [NSColor secondaryLabelColor]]];
    }];
    if (header.count) [stack setCustomSpacing:8 afterView:stack.arrangedSubviews.lastObject];
    [self buildBody];
    NSString *hint = self.reference.image || self.reference.note ? @"Cliquer pour ouvrir dans la visionneuse" : nil;
    if (hint) {
        NSTextField *h = [self label:hint font:[NSFont systemFontOfSize:10] color:[NSColor tertiaryLabelColor]];
        [stack addArrangedSubview:h];
        if (stack.arrangedSubviews.count > 1) [stack setCustomSpacing:8 afterView:stack.arrangedSubviews[stack.arrangedSubviews.count - 2]];
    }
    self.view = stack;
    [self updateSize];
}

/// Largeur du contenu : la plus longue ligne de texte ou l'image, 480 pt au plus ; les textes
/// sont repliés à cette largeur.
- (void)updateSize
{
    CGFloat width = 120;
    for (NSView *v in self.stack.arrangedSubviews) {
        if ([v isKindOfClass:[NSTextField class]]) {
            NSTextField *f = (NSTextField *)v;
            for (NSString *line in [f.stringValue componentsSeparatedByString:@"\n"]) {
                width = MAX(width, ceil([line sizeWithAttributes:@{NSFontAttributeName: f.font}].width) + 6);
            }
        } else {
            width = MAX(width, v.fittingSize.width);
        }
    }
    width = MIN(width, MGPreviewMaxWidth);
    for (NSView *v in self.stack.arrangedSubviews) {
        if ([v isKindOfClass:[NSTextField class]]) ((NSTextField *)v).preferredMaxLayoutWidth = width;
    }
    NSEdgeInsets in = self.stack.edgeInsets;
    if (!self.widthConstraint) {
        self.widthConstraint = [self.stack.widthAnchor constraintEqualToConstant:width + in.left + in.right];
        self.widthConstraint.active = YES;
    }
    self.widthConstraint.constant = width + in.left + in.right;
    [self.stack layoutSubtreeIfNeeded];
    self.preferredContentSize = self.stack.fittingSize;
}

- (void)setBody:(NSView *)view
{
    NSStackView *stack = self.stack;
    NSUInteger index = stack.arrangedSubviews.count;
    if (self.bodyView) {
        index = [stack.arrangedSubviews indexOfObject:self.bodyView];
        [stack removeArrangedSubview:self.bodyView];
        [self.bodyView removeFromSuperview];
    } else if (self.reference.image || self.reference.note) {
        // Le corps se place avant l'indication finale, s'il y en a une.
        index = stack.arrangedSubviews.count;
    }
    self.bodyView = view;
    [stack insertArrangedSubview:view atIndex:MIN(index, stack.arrangedSubviews.count)];
}

- (void)buildBody
{
    MGActReference *ref = self.reference;
    if (ref.note) {
        NSString *text = [MGActPreviewViewController excerptOfText:ref.note.text ?: @"" maxLines:15];
        NSFont *font = ref.note.format == 1 ? [NSFont monospacedSystemFontOfSize:11 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:12];
        [self setBody:[self label:text font:font color:[NSColor labelColor]]];
        return;
    }
    if (!ref.image) return;
    MGActImageLoader *loader = self.session.actImages;
    MGMedia *media = ref.image.media;
    switch ([loader availabilityOfMedia:media]) {
        case MGMediaMissing: {
            NSString *path = [loader URLForMedia:media].path ?: media.path;
            [self setBody:[self label:[NSString stringWithFormat:@"Fichier introuvable :\n%@", path.length ? path : @"(chemin vide)"]
                                 font:[NSFont systemFontOfSize:11] color:[NSColor systemRedColor]]];
            return;
        }
        case MGMediaRemote:
            if (![loader imageForMedia:media maxPixelSize:MGActImagePreviewPixelSize]) {
                [self setBody:[self label:@"Chargement de l’image…" font:[NSFont systemFontOfSize:11] color:[NSColor secondaryLabelColor]]];
                __weak typeof(self) weakSelf = self;
                [loader loadRemoteMedia:media completion:^(BOOL success) {
                    [weakSelf remoteImageLoaded:success];
                }];
                return;
            }
            break;
        case MGMediaAvailable:
            break;
    }
    [self showImage];
}

- (void)remoteImageLoaded:(BOOL)success
{
    if (success) [self showImage];
    else [self setBody:[self label:@"Image distante inaccessible" font:[NSFont systemFontOfSize:11] color:[NSColor systemRedColor]]];
    [self updateSize];
}

- (void)showImage
{
    MGFactImage *img = self.reference.image;
    CGImageRef cg = [self.session.actImages copyImageForMediaRef:img.mediaRef media:img.media region:YES maxPixelSize:MGActImagePreviewPixelSize];
    if (!cg) {
        [self setBody:[self label:@"Image illisible" font:[NSFont systemFontOfSize:11] color:[NSColor systemRedColor]]];
        return;
    }
    CGFloat w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    CGFloat scale = MIN(1, MIN(MGPreviewMaxWidth / w, MGPreviewMaxHeight / h));
    // Les petites zones sont agrandies jusqu'à 240 pt de large pour rester lisibles.
    if (w * scale < 240) scale = MIN(240 / w, MGPreviewMaxHeight / h);
    NSSize size = NSMakeSize(round(w * scale), round(h * scale));
    NSImage *image = [[NSImage alloc] initWithCGImage:cg size:size];
    CGImageRelease(cg);
    NSImageView *iv = [NSImageView imageViewWithImage:image];
    iv.imageScaling = NSImageScaleProportionallyUpOrDown;
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    [iv.widthAnchor constraintEqualToConstant:size.width].active = YES;
    [iv.heightAnchor constraintEqualToConstant:size.height].active = YES;
    [self setBody:iv];
}

@end
