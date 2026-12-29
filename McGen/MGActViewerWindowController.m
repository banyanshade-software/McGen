//
//  MGActViewerWindowController.m
//  McGen
//

#import "MGActViewerWindowController.h"
#import "MGFactDescriber.h"

#pragma mark - Vue de l'image

/// Dessine l'image à sa taille en pixels (1 pixel = 1 point à l'agrandissement 1) ; en mode
/// image entière, encadre la zone de la référence.
@interface MGActImageView : NSView
@property (nonatomic, nullable) CGImageRef image;
@property (nonatomic) CGRect highlightedRegion;   // normalisée, origine en haut à gauche ; vide : aucune
@end

@implementation MGActImageView

- (void)dealloc { CGImageRelease(_image); }

- (void)setImage:(CGImageRef)image
{
    if (image == _image) return;
    CGImageRelease(_image);
    _image = CGImageRetain(image);
    NSSize size = image ? NSMakeSize(CGImageGetWidth(image), CGImageGetHeight(image)) : NSMakeSize(1, 1);
    [self setFrameSize:size];
    self.needsDisplay = YES;
}

- (BOOL)isOpaque { return NO; }

- (void)drawRect:(NSRect)dirtyRect
{
    if (!_image) return;
    CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, NSRectToCGRect(self.bounds), _image);
    CGRect r = self.highlightedRegion;
    if (r.size.width > 0 && r.size.height > 0 && !(r.size.width >= 1 && r.size.height >= 1)) {
        NSRect b = self.bounds;
        NSRect zone = NSMakeRect(r.origin.x * b.size.width, (1 - r.origin.y - r.size.height) * b.size.height,
                                 r.size.width * b.size.width, r.size.height * b.size.height);
        // Assombrit le reste de l'image et encadre la zone.
        NSBezierPath *outside = [NSBezierPath bezierPathWithRect:b];
        [outside appendBezierPathWithRect:zone];
        outside.windingRule = NSWindingRuleEvenOdd;
        [[NSColor colorWithWhite:0 alpha:0.35] setFill];
        [outside fill];
        NSBezierPath *frame = [NSBezierPath bezierPathWithRect:zone];
        CGFloat magnification = self.enclosingScrollView.magnification ?: 1;
        frame.lineWidth = 2 / magnification;
        [[NSColor systemOrangeColor] setStroke];
        [frame stroke];
    }
}

@end

/// Centre le document quand il est plus petit que la zone visible.
@interface MGCenteringClipView : NSClipView
@end

@implementation MGCenteringClipView
- (NSRect)constrainBoundsRect:(NSRect)proposed
{
    NSRect r = [super constrainBoundsRect:proposed];
    NSRect doc = self.documentView.frame;
    if (r.size.width > doc.size.width) r.origin.x = (doc.size.width - r.size.width) / 2;
    if (r.size.height > doc.size.height) r.origin.y = (doc.size.height - r.size.height) / 2;
    return r;
}
@end

#pragma mark - Séparateur

/// Séparateur image / transcription : prévient quand l'utilisateur a fini de le déplacer.
@interface MGViewerSplitView : NSSplitView
@property (nonatomic, copy, nullable) void (^dividerMoved)(void);
@end

@implementation MGViewerSplitView
- (void)mouseDown:(NSEvent *)event
{
    // Le clic n'arrive ici que sur le séparateur ; la boucle de suivi du glissement est synchrone.
    [super mouseDown:event];
    if (self.dividerMoved) self.dividerMoved();
}
@end

#pragma mark - Fenêtre

/// Raccourcis de la visionneuse : ←/→ (images), ⌘+/⌘-/⌘0 (zoom), ⌘R (zone / image entière).
@interface MGActViewerWindow : NSWindow
@end

@implementation MGActViewerWindow

- (void)sendEvent:(NSEvent *)event
{
    MGActViewerWindowController *wc = (MGActViewerWindowController *)self.windowController;
    if (event.type == NSEventTypeKeyDown && [wc isKindOfClass:[MGActViewerWindowController class]]) {
        NSEventModifierFlags flags = event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift);
        NSString *chars = event.charactersIgnoringModifiers;
        unichar c = chars.length ? [chars characterAtIndex:0] : 0;
        // Les flèches restent au texte quand la transcription a le focus.
        BOOL textFocused = [self.firstResponder isKindOfClass:[NSTextView class]];
        if (!flags && !textFocused && c == NSLeftArrowFunctionKey) { [wc showPreviousImage:nil]; return; }
        if (!flags && !textFocused && c == NSRightArrowFunctionKey) { [wc showNextImage:nil]; return; }
        if (flags == NSEventModifierFlagCommand || flags == (NSEventModifierFlagCommand | NSEventModifierFlagShift)) {
            if (c == '+' || c == '=') { [wc zoomIn:nil]; return; }
            if (c == '-') { [wc zoomOut:nil]; return; }
            if (c == '0') { [wc zoomToFit:nil]; return; }
            if (c == 'r') { [wc toggleRegion:nil]; return; }
        }
    }
    [super sendEvent:event];
}

@end

#pragma mark - Visionneuse

static NSString *const MGViewerImageFractionKey = @"MGActViewerImageWidthFraction";

@interface MGActViewerWindowController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong, nullable) MGActReference *reference;
@property (nonatomic, copy) NSArray<MGFactImage *> *images;
@property (nonatomic, readwrite) NSInteger imageIndex;
@property (nonatomic, readwrite) BOOL showsRegion;

@property (nonatomic, strong) NSTextField *headerLabel;
@property (nonatomic, strong) NSTextField *counterLabel;
@property (nonatomic, strong) NSSegmentedControl *regionControl;
@property (nonatomic, strong) NSButton *previousButton;
@property (nonatomic, strong) NSButton *nextButton;
@property (nonatomic, strong) NSSplitView *split;
@property (nonatomic, strong) NSScrollView *imageScroll;
@property (nonatomic, strong) MGActImageView *imageView;
@property (nonatomic, strong) NSTextField *imageMessage;
@property (nonatomic, strong) NSView *imagePane;
@property (nonatomic, strong) NSScrollView *textScroll;
@property (nonatomic, strong) NSTextView *textView;
@end

@implementation MGActViewerWindowController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    NSWindow *window = [[MGActViewerWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1200, 780)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered defer:YES];
    window.minSize = NSMakeSize(520, 360);
    window.releasedWhenClosed = NO;
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    self = [super initWithWindow:window];
    if (self) {
        _session = session;
        _images = @[];
        _showsRegion = YES;
        window.delegate = self;
        [self buildContent];
        [window center];
        window.frameAutosaveName = @"MGActViewer";
    }
    return self;
}

- (NSButton *)button:(NSString *)symbol title:(NSString *)title action:(SEL)action tip:(NSString *)tip
{
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:title];
    NSButton *b = image ? [NSButton buttonWithImage:image target:self action:action] : [NSButton buttonWithTitle:title target:self action:action];
    b.bezelStyle = NSBezelStyleTexturedRounded;
    b.toolTip = tip;
    return b;
}

- (void)buildContent
{
    NSView *content = self.window.contentView;

    // Barre du haut : en-tête de l'acte, puis commandes.
    self.headerLabel = [NSTextField wrappingLabelWithString:@""];
    self.headerLabel.font = [NSFont systemFontOfSize:12];
    self.headerLabel.selectable = YES;
    [self.headerLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    self.previousButton = [self button:@"chevron.left" title:@"Précédente" action:@selector(showPreviousImage:) tip:@"Image précédente (←)"];
    self.nextButton = [self button:@"chevron.right" title:@"Suivante" action:@selector(showNextImage:) tip:@"Image suivante (→)"];
    self.counterLabel = [NSTextField labelWithString:@""];
    self.counterLabel.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    self.counterLabel.textColor = [NSColor secondaryLabelColor];
    self.regionControl = [NSSegmentedControl segmentedControlWithLabels:@[@"Zone", @"Image entière"]
                                                           trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                 target:self action:@selector(toggleRegion:)];
    self.regionControl.toolTip = @"Zone de l’acte ou image entière (⌘R)";
    NSButton *zoomOut = [self button:@"minus.magnifyingglass" title:@"Réduire" action:@selector(zoomOut:) tip:@"Réduire (⌘-)"];
    NSButton *zoomFit = [self button:@"arrow.up.left.and.down.right.magnifyingglass" title:@"Ajuster" action:@selector(zoomToFit:) tip:@"Ajuster à la fenêtre (⌘0)"];
    NSButton *zoomIn = [self button:@"plus.magnifyingglass" title:@"Agrandir" action:@selector(zoomIn:) tip:@"Agrandir (⌘+)"];

    // Commandes de l'image (navigation, zone, zoom), au-dessus de l'image.
    NSStackView *controls = [NSStackView stackViewWithViews:@[self.previousButton, self.counterLabel, self.nextButton,
                                                              self.regionControl, zoomOut, zoomFit, zoomIn]];
    controls.spacing = 6;
    [controls setCustomSpacing:16 afterView:self.nextButton];
    [controls setCustomSpacing:16 afterView:self.regionControl];
    controls.edgeInsets = NSEdgeInsetsMake(6, 10, 6, 10);
    controls.translatesAutoresizingMaskIntoConstraints = NO;
    [controls setHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];

    // En-tête de l'acte, sur toute la largeur.
    NSStackView *bar = [NSStackView stackViewWithViews:@[self.headerLabel]];
    bar.alignment = NSLayoutAttributeCenterY;
    bar.edgeInsets = NSEdgeInsetsMake(8, 12, 8, 12);
    bar.translatesAutoresizingMaskIntoConstraints = NO;

    // Image : défilement et zoom (pincement, ⌘+/⌘-).
    self.imageScroll = [[NSScrollView alloc] init];
    self.imageScroll.contentView = [[MGCenteringClipView alloc] init];
    self.imageScroll.hasVerticalScroller = YES;
    self.imageScroll.hasHorizontalScroller = YES;
    self.imageScroll.allowsMagnification = YES;
    self.imageScroll.minMagnification = 0.02;
    self.imageScroll.maxMagnification = 8;
    self.imageScroll.backgroundColor = [NSColor underPageBackgroundColor];
    self.imageScroll.drawsBackground = YES;
    self.imageScroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.imageView = [[MGActImageView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
    self.imageScroll.documentView = self.imageView;
    self.imageMessage = [NSTextField wrappingLabelWithString:@""];
    self.imageMessage.alignment = NSTextAlignmentCenter;
    self.imageMessage.textColor = [NSColor secondaryLabelColor];
    self.imageMessage.translatesAutoresizingMaskIntoConstraints = NO;
    self.imageMessage.selectable = YES;

    NSBox *controlsSeparator = [[NSBox alloc] init];
    controlsSeparator.boxType = NSBoxSeparator;
    controlsSeparator.translatesAutoresizingMaskIntoConstraints = NO;
    self.imagePane = [[NSView alloc] init];
    for (NSView *v in @[controls, controlsSeparator, self.imageScroll, self.imageMessage]) [self.imagePane addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [controls.topAnchor constraintEqualToAnchor:self.imagePane.topAnchor],
        [controls.centerXAnchor constraintEqualToAnchor:self.imagePane.centerXAnchor],
        [controlsSeparator.topAnchor constraintEqualToAnchor:controls.bottomAnchor],
        [controlsSeparator.leadingAnchor constraintEqualToAnchor:self.imagePane.leadingAnchor],
        [controlsSeparator.trailingAnchor constraintEqualToAnchor:self.imagePane.trailingAnchor],
        [self.imageScroll.topAnchor constraintEqualToAnchor:controlsSeparator.bottomAnchor],
        [self.imageScroll.leadingAnchor constraintEqualToAnchor:self.imagePane.leadingAnchor],
        [self.imageScroll.trailingAnchor constraintEqualToAnchor:self.imagePane.trailingAnchor],
        [self.imageScroll.bottomAnchor constraintEqualToAnchor:self.imagePane.bottomAnchor],
        [self.imageMessage.centerXAnchor constraintEqualToAnchor:self.imageScroll.centerXAnchor],
        [self.imageMessage.centerYAnchor constraintEqualToAnchor:self.imageScroll.centerYAnchor],
        [self.imageMessage.widthAnchor constraintLessThanOrEqualToAnchor:self.imagePane.widthAnchor constant:-40],
    ]];

    // Transcription en vis-à-vis.
    self.textScroll = [NSTextView scrollableTextView];
    self.textView = self.textScroll.documentView;
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.textContainerInset = NSMakeSize(14, 14);

    MGViewerSplitView *split = [[MGViewerSplitView alloc] init];
    __weak typeof(self) weakSelf = self;
    split.dividerMoved = ^{ [weakSelf saveDividerPosition]; };
    self.split = split;
    self.split.vertical = YES;
    self.split.dividerStyle = NSSplitViewDividerStyleThin;
    self.split.translatesAutoresizingMaskIntoConstraints = NO;
    [self.split addArrangedSubview:self.imagePane];
    [self.split addArrangedSubview:self.textScroll];
    [self.split setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:0];
    [self.split setHoldingPriority:NSLayoutPriorityDefaultLow + 10 forSubviewAtIndex:1];

    NSBox *separator = [[NSBox alloc] init];
    separator.boxType = NSBoxSeparator;
    separator.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:bar];
    [content addSubview:separator];
    [content addSubview:self.split];
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:content.topAnchor],
        [bar.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [separator.topAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [separator.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [self.split.topAnchor constraintEqualToAnchor:separator.bottomAnchor],
        [self.split.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [self.split.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [self.split.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [self.textScroll.widthAnchor constraintGreaterThanOrEqualToConstant:200],
        [self.imagePane.widthAnchor constraintGreaterThanOrEqualToConstant:200],
    ]];
}

#pragma mark Affichage

- (NSInteger)imageCount { return (NSInteger)self.images.count; }

- (NSString *)transcriptionText { return self.textView.string ?: @""; }

- (void)showReference:(MGActReference *)reference
{
    self.reference = reference;
    NSMutableArray *images = [NSMutableArray array];
    for (MGFactImage *img in reference.fact.images) if (img.media.isImage) [images addObject:img];
    if (images.count == 0 && reference.image) [images addObject:reference.image];   // image hors fait (personne)
    self.images = images;
    NSUInteger index = reference.image ? [images indexOfObjectIdenticalTo:reference.image] : 0;
    self.imageIndex = index == NSNotFound ? 0 : (NSInteger)index;
    self.showsRegion = YES;

    NSString *title = reference.fact ? [MGFactDescriber titleForFact:reference.fact relativeGender:MGGenderUnknown] : @"Image";
    self.window.title = [NSString stringWithFormat:@"Acte — %@", title];
    [self renderTranscriptions];
    [self layoutPanes];
    [self showWindow:nil];
    [self.window makeKeyAndOrderFront:nil];
    [self placeDivider];
    [self renderImage];
    if (reference.note) [self scrollToNote:reference.note];
}

- (void)layoutPanes
{
    BOOL hasText = self.reference.fact.transcriptions.count > 0;
    BOOL hasImage = self.images.count > 0;
    self.textScroll.hidden = !hasText;
    self.imagePane.hidden = !hasImage && hasText;
    [self.split adjustSubviews];
    self.previousButton.enabled = self.images.count > 1;
    self.nextButton.enabled = self.images.count > 1;
}

/// Image à gauche (1/3 par défaut), transcription à droite ; la proportion choisie est mémorisée.
- (void)placeDivider
{
    if (self.textScroll.hidden || self.imagePane.hidden) return;
    [self.window layoutIfNeeded];
    NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:MGViewerImageFractionKey];
    CGFloat fraction = saved ? MIN(MAX(saved.doubleValue, 0.15), 0.85) : 1.0 / 3.0;
    [self.split setPosition:round(self.split.bounds.size.width * fraction) ofDividerAtIndex:0];
    [self.split layoutSubtreeIfNeeded];
}

- (void)updateHeader
{
    MGFactImage *img = self.imageIndex < self.imageCount ? self.images[self.imageIndex] : nil;
    MGActReference *ref = [MGActReference referenceWithFact:self.reference.fact image:img ?: self.reference.image note:img ? nil : self.reference.note];
    NSArray *lines = [ref headerLinesWithSession:self.session];
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    [lines enumerateObjectsUsingBlock:^(NSString *line, NSUInteger i, BOOL *stop) {
        if (i) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:line attributes:@{
            NSFontAttributeName: i == 0 ? [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold] : [NSFont systemFontOfSize:11],
            NSForegroundColorAttributeName: i == 0 ? [NSColor labelColor] : [NSColor secondaryLabelColor]}]];
    }];
    self.headerLabel.attributedStringValue = s;
    self.counterLabel.stringValue = self.imageCount > 1 ? [NSString stringWithFormat:@"%ld / %ld", (long)self.imageIndex + 1, (long)self.imageCount] : @"";
    self.counterLabel.hidden = self.imageCount <= 1;
    self.previousButton.hidden = self.imageCount <= 1;
    self.nextButton.hidden = self.imageCount <= 1;
    BOOL hasRegion = img.mediaRef.hasRegion;
    self.regionControl.hidden = !hasRegion;
    self.regionControl.selectedSegment = self.showsRegion ? 0 : 1;
}

- (void)showMessage:(nullable NSString *)message
{
    self.imageMessage.stringValue = message ?: @"";
    self.imageMessage.hidden = message == nil;
    self.imageScroll.hidden = message != nil;
}

- (void)renderImage
{
    [self updateHeader];
    if (self.imageCount == 0) {
        self.imageView.image = NULL;
        [self showMessage:@"Pas d’image pour cet acte."];
        return;
    }
    MGFactImage *img = self.images[self.imageIndex];
    MGActImageLoader *loader = self.session.actImages;
    MGMediaAvailability availability = [loader availabilityOfMedia:img.media];
    if (availability == MGMediaMissing) {
        self.imageView.image = NULL;
        NSString *path = [loader URLForMedia:img.media].path ?: img.media.path;
        [self showMessage:[NSString stringWithFormat:@"Fichier introuvable :\n%@", path.length ? path : @"(chemin vide)"]];
        return;
    }
    if (availability == MGMediaRemote && ![loader imageForMedia:img.media maxPixelSize:0]) {
        [self showMessage:@"Chargement de l’image…"];
        __weak typeof(self) weakSelf = self;
        [loader loadRemoteMedia:img.media completion:^(BOOL success) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.images.count <= (NSUInteger)strongSelf.imageIndex || strongSelf.images[strongSelf.imageIndex] != img) return;
            if (success) [strongSelf renderImage];
            else [strongSelf showMessage:@"Image distante inaccessible."];
        }];
        return;
    }
    BOOL region = self.showsRegion && img.mediaRef.hasRegion;
    CGImageRef cg = [loader copyImageForMediaRef:img.mediaRef media:img.media region:region maxPixelSize:0];
    if (!cg) {
        self.imageView.image = NULL;
        [self showMessage:@"Image illisible."];
        return;
    }
    [self showMessage:nil];
    self.imageView.image = cg;
    self.imageView.highlightedRegion = (!region && img.mediaRef.hasRegion) ? img.mediaRef.normalizedRegion : CGRectZero;
    CGImageRelease(cg);
    [self.window layoutIfNeeded];
    [self zoomToFit:nil];
}

- (void)renderTranscriptions
{
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    NSArray<MGNote *> *notes = self.reference.fact.transcriptions;
    if (!notes.count && self.reference.note) notes = @[self.reference.note];
    [notes enumerateObjectsUsingBlock:^(MGNote *note, NSUInteger i, BOOL *stop) {
        if (i) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n\n"]];
        MGActReference *r = [MGActReference referenceWithFact:self.reference.fact image:nil note:note];
        NSString *heading = nil;
        MGFactSource *source = [r primarySource];
        if (notes.count > 1 || source) {
            NSMutableArray *parts = [NSMutableArray array];
            if (notes.count > 1) [parts addObject:[NSString stringWithFormat:@"Transcription %lu", (unsigned long)i + 1]];
            if (source.page.length) [parts addObject:source.page];
            else if (source.source.title.length) [parts addObject:source.source.title];
            heading = [parts componentsJoinedByString:@" — "];
        }
        if (heading.length) {
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:[heading stringByAppendingString:@"\n"] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
                NSForegroundColorAttributeName: [NSColor secondaryLabelColor], @"MGNoteHandle": note.handle}]];
        }
        NSFont *font = note.format == 1 ? [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular] : [NSFont systemFontOfSize:13];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 2;
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:note.text ?: @"" attributes:@{
            NSFontAttributeName: font, NSForegroundColorAttributeName: [NSColor labelColor],
            NSParagraphStyleAttributeName: ps, @"MGNoteHandle": note.handle}]];
    }];
    [self.textView.textStorage setAttributedString:s];
    [self.textView scrollRangeToVisible:NSMakeRange(0, 0)];
}

- (void)scrollToNote:(MGNote *)note
{
    NSTextStorage *ts = self.textView.textStorage;
    __block NSRange found = NSMakeRange(NSNotFound, 0);
    [ts enumerateAttribute:@"MGNoteHandle" inRange:NSMakeRange(0, ts.length) options:0 usingBlock:^(id value, NSRange range, BOOL *stop) {
        if ([value isEqual:note.handle]) { found = range; *stop = YES; }
    }];
    if (found.location != NSNotFound) {
        [self.textView scrollRangeToVisible:found];
        [self.textView showFindIndicatorForRange:NSMakeRange(found.location, MIN(found.length, (NSUInteger)40))];
    }
}

#pragma mark Actions

- (IBAction)showNextImage:(id)sender
{
    if (self.imageCount < 2) return;
    self.imageIndex = (self.imageIndex + 1) % self.imageCount;
    self.showsRegion = YES;
    [self renderImage];
}

- (IBAction)showPreviousImage:(id)sender
{
    if (self.imageCount < 2) return;
    self.imageIndex = (self.imageIndex + self.imageCount - 1) % self.imageCount;
    self.showsRegion = YES;
    [self renderImage];
}

- (IBAction)toggleRegion:(id)sender
{
    if ([sender isKindOfClass:[NSSegmentedControl class]]) self.showsRegion = [sender selectedSegment] == 0;
    else self.showsRegion = !self.showsRegion;
    [self renderImage];
}

- (IBAction)zoomIn:(id)sender { [self magnifyBy:1.25]; }
- (IBAction)zoomOut:(id)sender { [self magnifyBy:0.8]; }

- (void)magnifyBy:(CGFloat)factor
{
    NSClipView *clip = self.imageScroll.contentView;
    NSPoint center = NSMakePoint(NSMidX(clip.bounds), NSMidY(clip.bounds));
    [self.imageScroll setMagnification:self.imageScroll.magnification * factor centeredAtPoint:center];
    self.imageView.needsDisplay = YES;
}

- (IBAction)zoomToFit:(id)sender
{
    NSSize doc = self.imageView.frame.size;
    NSSize visible = self.imageScroll.contentSize;
    if (doc.width < 2 || visible.width < 2) return;
    CGFloat m = MIN(visible.width / doc.width, visible.height / doc.height) * 0.98;
    m = MIN(MAX(m, self.imageScroll.minMagnification), 4);
    self.imageScroll.magnification = m;
    self.imageView.needsDisplay = YES;
}

- (void)saveDividerPosition
{
    if (self.textScroll.hidden || self.imagePane.hidden) return;
    CGFloat w = self.split.bounds.size.width;
    if (w > 0) [[NSUserDefaults standardUserDefaults] setDouble:NSWidth(self.imagePane.frame) / w forKey:MGViewerImageFractionKey];
}

- (void)windowDidResize:(NSNotification *)notification
{
    // Les deux parties gardent leur proportion quand la fenêtre change de taille.
    [self placeDivider];
    self.imageView.needsDisplay = YES;
}

@end
