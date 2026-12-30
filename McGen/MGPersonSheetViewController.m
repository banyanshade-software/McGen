//
//  MGPersonSheetViewController.m
//  McGen
//

#import "MGPersonSheetViewController.h"
#import "MGFactDescriber.h"
#import "MGGrampsEnums.h"
#import "MGActReference.h"
#import "MGActPreviewViewController.h"
#import "MGActViewerWindowController.h"
#import <objc/runtime.h>
#import <MapKit/MapKit.h>
#import <CoreImage/CoreImage.h>

static NSString *const MGCollapsedSectionsKey = @"MGSheetCollapsedSections";
static NSString *const MGLinkScheme = @"mcgen";

@interface MGPersonSheetViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSTextView *textView;
@property (nonatomic, copy, nullable) NSString *currentHandle;
/// Actes de la fiche affichée, désignés par leur indice dans les liens « mcgen://act/<i> ».
@property (nonatomic, strong) NSMutableArray<MGActReference *> *actReferences;
@property (nonatomic, strong, nullable) MGActReference *hoveredAct;
@property (nonatomic, strong, nullable) NSPopover *previewPopover;
@property (nonatomic, strong, nullable) NSTimer *hoverTimer;
@property (nonatomic, strong, nullable) MGActViewerWindowController *viewer;
/// Cartes déjà calculées (« personne|largeur|sombre » → image), et calculs en cours.
@property (nonatomic, strong) NSCache<NSString *, NSImage *> *mapCache;
@property (nonatomic, strong) NSMutableSet<NSString *> *mapsInProgress;
/// Zone affichée par la petite carte (gardée tant qu'elle contient les lieux de la personne).
@property (nonatomic) MGGeoBox mapBox;
@end

@implementation MGPersonSheetViewController {
    NSMutableAttributedString *_text;
    NSArray<NSTextBlock *> *_cellBlocks;   // cellule où placer les paragraphes (colonne de gauche de l'en-tête)
    CGFloat _renderedWidth;
}

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (void)loadView
{
    NSScrollView *scroll = [NSTextView scrollableTextView];
    NSTextView *tv = scroll.documentView;
    // NSTextTable (photo à côté du nom, colonne des dates) n'existe qu'avec TextKit 1 :
    // demander le layoutManager fait basculer la vue en TextKit 1.
    (void)tv.layoutManager;
    tv.editable = NO;
    tv.selectable = YES;
    tv.richText = YES;
    tv.drawsBackground = YES;
    tv.backgroundColor = [NSColor textBackgroundColor];
    tv.textContainerInset = NSMakeSize(16, 18);
    tv.delegate = self;
    // Couleur des liens posée au cas par cas (noms en couleur de lien, titres de section en gris).
    tv.linkTextAttributes = @{NSCursorAttributeName: [NSCursor pointingHandCursor]};
    tv.automaticLinkDetectionEnabled = NO;
    self.textView = tv;
    self.view = scroll;
    // Survol des actes : aperçu après 0,4 s.
    [tv addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                    options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                                            NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                                      owner:self userInfo:nil]];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sheetScrolled:)
                                                 name:NSViewBoundsDidChangeNotification object:scroll.contentView];
    scroll.contentView.postsBoundsChangedNotifications = YES;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_hoverTimer invalidate];
}

#pragma mark - Aperçu des actes au survol

/// Acte sous le pointeur (et le rectangle de son texte, en coordonnées de la vue texte).
- (nullable MGActReference *)actAtPoint:(NSPoint)point rect:(NSRect *)rect
{
    NSTextView *tv = self.textView;
    NSLayoutManager *lm = tv.layoutManager;
    if (!tv.textStorage.length) return nil;
    NSPoint p = NSMakePoint(point.x - tv.textContainerOrigin.x, point.y - tv.textContainerOrigin.y);
    CGFloat fraction = 0;
    NSUInteger glyph = [lm glyphIndexForPoint:p inTextContainer:tv.textContainer fractionOfDistanceThroughGlyph:&fraction];
    if (glyph >= lm.numberOfGlyphs) return nil;
    NSRect glyphRect = [lm boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:tv.textContainer];
    if (!NSPointInRect(p, NSInsetRect(glyphRect, -1, -1))) return nil;
    NSUInteger index = [lm characterIndexForGlyphAtIndex:glyph];
    NSRange range;
    MGActReference *ref = [tv.textStorage attribute:MGActAttributeName atIndex:index effectiveRange:&range];
    if (ref && rect) {
        NSRange glyphs = [lm glyphRangeForCharacterRange:range actualCharacterRange:NULL];
        *rect = NSOffsetRect([lm boundingRectForGlyphRange:glyphs inTextContainer:tv.textContainer],
                             tv.textContainerOrigin.x, tv.textContainerOrigin.y);
    }
    return ref;
}

- (void)mouseMoved:(NSEvent *)event
{
    NSPoint point = [self.textView convertPoint:event.locationInWindow fromView:nil];
    NSRect rect = NSZeroRect;
    MGActReference *ref = [self actAtPoint:point rect:&rect];
    if (ref == self.hoveredAct) return;
    [self cancelPreview];
    self.hoveredAct = ref;
    if (!ref) return;
    __weak typeof(self) weakSelf = self;
    self.hoverTimer = [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:NO block:^(NSTimer *timer) {
        [weakSelf showPreviewForAct:ref relativeToRect:rect];
    }];
}

- (void)mouseExited:(NSEvent *)event
{
    [self cancelPreview];
    self.hoveredAct = nil;
}

- (void)sheetScrolled:(NSNotification *)note
{
    [self cancelPreview];
    self.hoveredAct = nil;
}

- (void)cancelPreview
{
    [self.hoverTimer invalidate];
    self.hoverTimer = nil;
    [self.previewPopover close];
    self.previewPopover = nil;
}

- (void)showPreviewForAct:(MGActReference *)ref relativeToRect:(NSRect)rect
{
    if (self.hoveredAct != ref || !self.view.window.isVisible) return;
    MGActPreviewViewController *vc = [[MGActPreviewViewController alloc] initWithSession:self.session reference:ref];
    NSPopover *popover = [[NSPopover alloc] init];
    popover.behavior = NSPopoverBehaviorApplicationDefined;
    popover.animates = NO;
    popover.contentViewController = vc;
    self.previewPopover = popover;
    [popover showRelativeToRect:rect ofView:self.textView preferredEdge:NSRectEdgeMaxY];
}

- (void)openViewerForAct:(MGActReference *)ref
{
    [self cancelPreview];
    if (!ref.image && !ref.note && !ref.fact.transcriptions.count && !ref.fact.images.count) return;
    if (!self.viewer) self.viewer = [[MGActViewerWindowController alloc] initWithSession:self.session];
    [self.viewer showReference:ref];
}

/// Indice d'un acte dans la fiche, pour son lien.
- (NSURL *)actURL:(MGActReference *)ref
{
    [self.actReferences addObject:ref];
    return [self linkURLWithHost:@"act" argument:[NSString stringWithFormat:@"%lu", (unsigned long)self.actReferences.count - 1]];
}

- (void)viewDidLayout
{
    [super viewDidLayout];
    // La taille des cases d'actes suit la largeur du panneau.
    CGFloat w = self.view.bounds.size.width;
    if (self.currentHandle && fabs(w - _renderedWidth) > 12) {
        NSPoint origin = self.textView.enclosingScrollView.contentView.bounds.origin;
        [self render];
        [self.textView scrollPoint:origin];
    }
}

- (NSAttributedString *)renderedText
{
    return [self.textView.textStorage copy] ?: [[NSAttributedString alloc] init];
}

#pragma mark - Styles

- (NSFont *)bodyFont { return [NSFont systemFontOfSize:13]; }
- (NSFont *)smallFont { return [NSFont systemFontOfSize:11]; }

- (NSDictionary *)body { return @{NSFontAttributeName: self.bodyFont, NSForegroundColorAttributeName: [NSColor labelColor]}; }
- (NSDictionary *)secondary { return @{NSFontAttributeName: self.bodyFont, NSForegroundColorAttributeName: [NSColor secondaryLabelColor]}; }
- (NSDictionary *)small { return @{NSFontAttributeName: self.smallFont, NSForegroundColorAttributeName: [NSColor secondaryLabelColor]}; }
- (NSDictionary *)strong { return @{NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold], NSForegroundColorAttributeName: [NSColor labelColor]}; }

- (void)append:(NSString *)string attributes:(NSDictionary *)attributes
{
    if (string.length) [_text appendAttributedString:[[NSAttributedString alloc] initWithString:string attributes:attributes]];
}

- (void)newParagraph:(NSParagraphStyle *)style
{
    if (_cellBlocks && !style.textBlocks.count) {
        NSMutableParagraphStyle *ps = [style mutableCopy];
        ps.textBlocks = _cellBlocks;
        style = ps;
    }
    NSUInteger start = _text.length;
    [self append:@"\n" attributes:self.body];
    // Le style s'applique au paragraphe qui vient de se terminer.
    NSRange para = [_text.string paragraphRangeForRange:NSMakeRange(start, 0)];
    [_text addAttribute:NSParagraphStyleAttributeName value:style range:para];
}

- (NSParagraphStyle *)paragraphWithSpacingBefore:(CGFloat)before after:(CGFloat)after indent:(CGFloat)indent
{
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.paragraphSpacingBefore = before;
    ps.paragraphSpacing = after;
    ps.firstLineHeadIndent = indent;
    ps.headIndent = indent;
    ps.lineBreakMode = NSLineBreakByWordWrapping;
    return ps;
}

#pragma mark - Liens

- (NSURL *)personURL:(NSString *)handle
{
    NSURLComponents *c = [[NSURLComponents alloc] init];
    c.scheme = MGLinkScheme;
    c.host = @"person";
    c.path = [@"/" stringByAppendingString:handle];
    return c.URL;
}

- (NSString *)nameOf:(NSString *)handle
{
    MGPerson *p = [self.session.database personWithHandle:handle];
    NSString *name = [self.session.formatter displayPerson:p];
    return name.length ? name : @"(sans nom)";
}

/// Nom cliquable de la personne, suivi de ses années (« 1907–1975 »).
- (void)appendPerson:(NSString *)handle withLife:(BOOL)withLife
{
    if (!handle) return;
    MGPerson *p = [self.session.database personWithHandle:handle];
    if (!p) {
        [self append:@"(personne absente de la base)" attributes:self.secondary];
        return;
    }
    [self append:[self nameOf:handle] attributes:@{
        NSFontAttributeName: self.bodyFont,
        NSForegroundColorAttributeName: [NSColor linkColor],
        NSLinkAttributeName: [self personURL:handle],
        NSToolTipAttributeName: p.grampsID,
    }];
    if (withLife) {
        NSString *life = [MGTreeSession lifeSpanForSummary:[self.session summaryForHandle:handle]];
        if (life.length) [self append:[NSString stringWithFormat:@" (%@)", life] attributes:self.secondary];
    }
}

- (BOOL)textView:(NSTextView *)textView clickedOnLink:(id)link atIndex:(NSUInteger)charIndex
{
    NSURL *url = [link isKindOfClass:[NSURL class]] ? link : [NSURL URLWithString:[link description]];
    if (![url.scheme isEqualToString:MGLinkScheme]) return NO;
    NSString *arg = url.path.length > 1 ? [url.path substringFromIndex:1] : @"";
    if ([url.host isEqualToString:@"person"] && arg.length) {
        if (self.personChosen) self.personChosen(arg);
    } else if ([url.host isEqualToString:@"act"] && arg.length) {
        NSInteger i = arg.integerValue;
        if (i >= 0 && i < (NSInteger)self.actReferences.count) [self openViewerForAct:self.actReferences[i]];
    } else if ([url.host isEqualToString:@"map"] && arg.length) {
        if (self.mapRequested) self.mapRequested(arg);
    } else if ([url.host isEqualToString:@"edit"] && arg.length) {
        if (self.editRequested) self.editRequested(arg);
    } else if ([url.host isEqualToString:@"toggle"] && arg.length) {
        NSMutableArray *collapsed = [[[NSUserDefaults standardUserDefaults] arrayForKey:MGCollapsedSectionsKey] ?: @[] mutableCopy];
        if ([collapsed containsObject:arg]) [collapsed removeObject:arg];
        else [collapsed addObject:arg];
        [[NSUserDefaults standardUserDefaults] setObject:collapsed forKey:MGCollapsedSectionsKey];
        NSPoint origin = self.textView.enclosingScrollView.contentView.bounds.origin;
        [self render];
        [self.textView scrollPoint:origin];
    }
    return YES;
}

#pragma mark - Sections

/// Titre de section repliable ; renvoie NO si la section est repliée.
- (BOOL)appendSection:(NSString *)key title:(NSString *)title
{
    BOOL collapsed = [[[NSUserDefaults standardUserDefaults] arrayForKey:MGCollapsedSectionsKey] containsObject:key];
    NSURLComponents *c = [[NSURLComponents alloc] init];
    c.scheme = MGLinkScheme;
    c.host = @"toggle";
    c.path = [@"/" stringByAppendingString:key];
    [self append:[NSString stringWithFormat:@"%@ %@", collapsed ? @"▸" : @"▾", title.localizedUppercaseString] attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: [NSColor secondaryLabelColor],
        NSLinkAttributeName: c.URL,
        NSKernAttributeName: @0.5,
        NSToolTipAttributeName: collapsed ? @"Déplier" : @"Replier",
    }];
    [self newParagraph:[self paragraphWithSpacingBefore:18 after:6 indent:0]];
    return !collapsed;
}

- (NSParagraphStyle *)lineStyle { return [self paragraphWithSpacingBefore:0 after:3 indent:0]; }

/// Ligne « Libellé : contenu ».
- (void)appendLabel:(NSString *)label
{
    [self append:[label stringByAppendingString:@" : "] attributes:self.secondary];
}

#pragma mark - Rendu

- (void)showPerson:(NSString *)handle
{
    [self view];
    self.currentHandle = handle;
    [self render];
    [self.textView scrollPoint:NSZeroPoint];
}

- (void)render
{
    _text = [[NSMutableAttributedString alloc] init];
    [self cancelPreview];
    self.hoveredAct = nil;
    self.actReferences = [NSMutableArray array];
    _renderedWidth = self.view.bounds.size.width;
    MGPerson *person = self.currentHandle ? [self.session.database personWithHandle:self.currentHandle] : nil;
    if (!person) {
        [self append:@"Aucune personne sélectionnée." attributes:self.secondary];
    } else {
        NSArray<MGFact *> *facts = [self.session.factService factsForPersonHandle:person.handle includeContext:YES];
        MGFamilyInfo *family = [self.session.factService familyInfoForPersonHandle:person.handle];
        MGFactService *service = self.session.factService;
        [self renderHeader:person facts:facts family:family];
        [self renderActs:[service actsForPersonHandle:person.handle facts:facts]];
        [self renderOccupations:[service occupationsForPersonHandle:person.handle facts:facts]];
        [self renderChronology:facts person:person];
        [self renderDetails:person];
    }
    [self.textView.textStorage setAttributedString:_text];
}

- (MGDate *)birthDateOf:(MGPerson *)person
{
    return person.birthRef ? [self.session.database eventWithHandle:person.birthRef.ref].date : nil;
}

- (NSString *)datePlaceOfEvent:(MGEvent *)event
{
    NSMutableArray *parts = [NSMutableArray array];
    NSString *date = [self.session.formatter stringFromDate:event.date];
    NSString *place = [self.session.formatter displayPlaceOfEvent:event];
    if (date.length) [parts addObject:date];
    if (place.length) [parts addObject:place];
    return [parts componentsJoinedByString:@", "];
}

#pragma mark En-tête

/// En-tête : nom, sexe · n° · étiquettes, naissance et décès, puis la famille ; à droite, la
/// petite carte des lieux de la personne (carrée), s'il y en a.
- (void)renderHeader:(MGPerson *)person facts:(NSArray<MGFact *> *)facts family:(MGFamilyInfo *)family
{
    NSArray *pins = [self mapPinsForFacts:facts];
    NSTextTableBlock *textCell = nil, *mapCell = nil;
    CGFloat side = floor(MIN(230, MAX(150, self.contentWidth * 0.36)));
    if (pins.count) {
        NSTextTable *table = [[NSTextTable alloc] init];
        table.numberOfColumns = 2;
        table.collapsesBorders = YES;
        textCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:0 rowSpan:1 startingColumn:0 columnSpan:1];
        textCell.verticalAlignment = NSTextBlockTopAlignment;
        [textCell setWidth:12 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMaxXEdge];
        mapCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:0 rowSpan:1 startingColumn:1 columnSpan:1];
        [mapCell setContentWidth:side type:NSTextBlockAbsoluteValueType];
        mapCell.verticalAlignment = NSTextBlockTopAlignment;
    }
    NSParagraphStyle *(^style)(CGFloat) = ^NSParagraphStyle *(CGFloat after) {
        NSMutableParagraphStyle *ps = [[self paragraphWithSpacingBefore:0 after:after indent:0] mutableCopy];
        if (textCell) ps.textBlocks = @[textCell];
        return ps;
    };
    [self append:[self.session.formatter displayPerson:person] ?: @"" attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:20 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: [NSColor labelColor]}];
    if (self.editable) {
        [self append:@"   " attributes:self.small];
        [self appendActionLink:@"modifier" request:@"modifier"];
    }
    [self newParagraph:style(2)];

    NSMutableArray *sub = [NSMutableArray arrayWithObjects:[MGFactDescriber genderLabel:person.gender], person.grampsID, nil];
    for (NSString *th in person.tagHandles) {
        MGTag *tag = [self.session.database tagWithHandle:th];
        if (tag.name.length) [sub addObject:tag.name];
    }
    [self append:[sub componentsJoinedByString:@" · "] attributes:self.small];
    [self newParagraph:style(8)];

    MGDate *birthDate = [self birthDateOf:person];
    if (person.birthRef) {
        MGEvent *e = [self.session.database eventWithHandle:person.birthRef.ref];
        NSString *line = [self datePlaceOfEvent:e];
        if (line.length) {
            [self appendLabel:e.type.localizedName ?: @"Naissance"];
            [self append:line attributes:self.body];
            [self newParagraph:style(2)];
        }
    }
    if (person.deathRef) {
        MGEvent *e = [self.session.database eventWithHandle:person.deathRef.ref];
        NSString *line = [self datePlaceOfEvent:e];
        if (line.length) {
            [self appendLabel:e.type.localizedName ?: @"Décès"];
            [self append:line attributes:self.body];
            NSString *age = [MGFactDescriber ageFromDate:birthDate toDate:e.date];
            if (age) [self append:[NSString stringWithFormat:@" (à %@)", age] attributes:self.secondary];
            [self newParagraph:style(2)];
        }
    }
    // La famille, juste sous le nom (dans la colonne de gauche quand il y a une carte).
    _cellBlocks = textCell ? @[textCell] : nil;
    [self renderFamily:family person:person];
    _cellBlocks = nil;
    if (mapCell) {
        [self appendMapForPerson:person pins:pins side:side cell:mapCell];
        // Fin du tableau : paragraphe vide hors bloc.
        [self newParagraph:[self paragraphWithSpacingBefore:0 after:0 indent:0]];
    }
}

#pragma mark Actes

/// Case d'acte de la taille demandée : l'image (zone de la référence) ajustée, sur fond encadré ;
/// sans image, une case vide avec `emptyText`.
- (NSImage *)boxForImage:(nullable MGFactImage *)img size:(NSSize)size emptyText:(NSString *)emptyText
{
    MGActImageLoader *loader = self.session.actImages;
    CGImageRef image = NULL;
    if (img) {
        switch ([loader availabilityOfMedia:img.media]) {
            case MGMediaMissing:
                emptyText = size.width < 80 ? @"⚠︎" : @"Image introuvable";
                break;
            case MGMediaRemote:
                if (![loader imageForMedia:img.media maxPixelSize:MGActImagePreviewPixelSize]) {
                    emptyText = size.width < 80 ? @"…" : @"Chargement…";
                    __weak typeof(self) weakSelf = self;
                    [loader loadRemoteMedia:img.media completion:^(BOOL success) {
                        typeof(self) strongSelf = weakSelf;
                        if (!success || !strongSelf) return;
                        NSPoint origin = strongSelf.textView.enclosingScrollView.contentView.bounds.origin;
                        [strongSelf render];
                        [strongSelf.textView scrollPoint:origin];
                    }];
                    break;
                }
                // fallthrough : déjà chargée
            case MGMediaAvailable:
                image = [loader copyImageForMediaRef:img.mediaRef media:img.media region:YES maxPixelSize:MGActImagePreviewPixelSize];
                if (!image) emptyText = size.width < 80 ? @"⚠︎" : @"Image illisible";
                break;
        }
    }
    NSImage *result = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect dst) {
        NSRect box = NSInsetRect(dst, 0.5, 0.5);
        NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:box xRadius:5 yRadius:5];
        [[NSColor quaternaryLabelColor] setFill];
        [frame fill];
        if (image) {
            CGFloat w = CGImageGetWidth(image), h = CGImageGetHeight(image);
            CGFloat scale = MIN((box.size.width - 4) / w, (box.size.height - 4) / h);
            NSRect r = NSMakeRect(NSMidX(box) - w * scale / 2, NSMidY(box) - h * scale / 2, w * scale, h * scale);
            CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
            CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
            CGContextDrawImage(ctx, NSRectToCGRect(r), image);
        } else {
            CGFloat dash[] = {4, 3};
            [frame setLineDash:dash count:2 phase:0];
            [[NSColor tertiaryLabelColor] setStroke];
            [frame stroke];
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.alignment = NSTextAlignmentCenter;
            NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:11],
                                    NSForegroundColorAttributeName: [NSColor tertiaryLabelColor],
                                    NSParagraphStyleAttributeName: ps};
            NSRect textRect = [emptyText boundingRectWithSize:NSMakeSize(box.size.width - 8, box.size.height)
                                                      options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs];
            [emptyText drawInRect:NSMakeRect(NSMinX(box) + 4, NSMidY(box) - textRect.size.height / 2, box.size.width - 8, textRect.size.height)
                   withAttributes:attrs];
        }
        return YES;
    }];
    if (image) {
        // Libère l'image avec le NSImage (le bloc de dessin peut être rappelé à chaque affichage).
        objc_setAssociatedObject(result, _cmd, (__bridge_transfer id)image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return result;
}

- (NSURL *)linkURLWithHost:(NSString *)host argument:(NSString *)arg
{
    NSURLComponents *c = [[NSURLComponents alloc] init];
    c.scheme = MGLinkScheme;
    c.host = host;
    c.path = [@"/" stringByAppendingString:arg];
    return c.URL;
}

- (void)appendActImage:(MGActSlot *)slot size:(NSSize)size emptyText:(NSString *)emptyText
{
    NSTextAttachment *att = [[NSTextAttachment alloc] init];
    att.image = [self boxForImage:slot.image size:size emptyText:emptyText];
    NSMutableAttributedString *s = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
    if (slot.fact || slot.image) {
        MGActReference *ref = [MGActReference referenceWithFact:slot.fact image:slot.image note:nil];
        NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithObject:ref forKey:MGActAttributeName];
        BOOL openable = slot.image || slot.fact.transcriptions.count;
        if (openable) attrs[NSLinkAttributeName] = [self actURL:ref];
        [s addAttributes:attrs range:NSMakeRange(0, s.length)];
    }
    [_text appendAttributedString:s];
}

- (CGFloat)contentWidth
{
    CGFloat w = self.textView.enclosingScrollView.contentSize.width;
    if (w < 100) w = 420;
    return w - 2 * self.textView.textContainerInset.width - 2 * self.textView.textContainer.lineFragmentPadding;
}

- (void)renderActs:(MGPersonActs *)acts
{
    CGFloat gap = 10;
    if (_text.length) {
        // Un peu d'air entre l'en-tête et les cases.
        NSRange last = [_text.string paragraphRangeForRange:NSMakeRange(_text.length - 1, 0)];
        NSMutableParagraphStyle *ps = [[_text attribute:NSParagraphStyleAttributeName atIndex:last.location effectiveRange:NULL] mutableCopy];
        ps.paragraphSpacing = 12;
        [_text addAttribute:NSParagraphStyleAttributeName value:ps range:last];
    }
    CGFloat boxWidth = floor(MIN(MAX((self.contentWidth - 2 * gap) / 3 - 1, 80), 170));
    NSSize boxSize = NSMakeSize(boxWidth, round(boxWidth * 0.62));
    NSTextTable *table = [[NSTextTable alloc] init];
    table.numberOfColumns = 3;
    table.collapsesBorders = YES;
    table.layoutAlgorithm = NSTextTableFixedLayoutAlgorithm;
    NSArray *defaults = @[@"Naissance", @"Mariage", @"Décès"];
    NSInteger column = 0;
    for (MGActSlot *slot in acts.keyActs) {
        NSTextTableBlock *cell = [[NSTextTableBlock alloc] initWithTable:table startingRow:0 rowSpan:1 startingColumn:column columnSpan:1];
        [cell setContentWidth:boxWidth type:NSTextBlockAbsoluteValueType];
        if (column < 2) [cell setWidth:gap type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMaxXEdge];
        cell.verticalAlignment = NSTextBlockTopAlignment;
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.textBlocks = @[cell];
        ps.alignment = NSTextAlignmentCenter;

        NSString *empty = slot.fact ? @"Pas d’image de l’acte" : @"Aucun acte";
        [self appendActImage:slot size:boxSize emptyText:empty];
        [self newParagraph:ps];

        NSMutableParagraphStyle *caption = [ps mutableCopy];
        caption.paragraphSpacingBefore = 3;
        NSString *title = slot.fact.type.localizedName.length ? slot.fact.type.localizedName : defaults[column];
        [self append:title attributes:slot.fact ? self.strong : self.secondary];
        [self newParagraph:caption];
        NSString *date = slot.fact ? [self.session.formatter stringFromDate:slot.fact.date] : nil;
        NSMutableParagraphStyle *dateStyle = [ps mutableCopy];
        [self append:date.length ? date : @" " attributes:self.small];
        [self newParagraph:dateStyle];
        column++;
    }
    // Miniatures des autres actes, sous les trois cases.
    if (acts.otherActs.count) {
        NSSize thumb = NSMakeSize(54, 54);
        for (MGActSlot *slot in acts.otherActs) {
            [self appendActImage:slot size:thumb emptyText:@""];
            [self append:@" " attributes:self.body];
        }
        [self newParagraph:[self paragraphWithSpacingBefore:8 after:0 indent:0]];
    } else {
        [self newParagraph:[self paragraphWithSpacingBefore:0 after:0 indent:0]];
    }
}

#pragma mark Professions

/// Synthèse : les intitulés distincts, sans dates ni lieux (le détail est dans la chronologie).
- (void)renderOccupations:(NSArray<MGOccupation *> *)occupations
{
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (MGOccupation *o in occupations) {
        NSString *key = o.title.localizedLowercaseString;
        if (!o.title.length || [seen containsObject:key]) continue;
        [seen addObject:key];
        [titles addObject:o.title];
    }
    if (!titles.count) return;
    [self appendLabel:titles.count > 1 ? @"Professions" : @"Profession"];
    [self append:[titles componentsJoinedByString:@", "] attributes:self.body];
    [self newParagraph:[self paragraphWithSpacingBefore:10 after:0 indent:0]];
}

#pragma mark Famille

/// Lien d'action de la fiche (base modifiable) : petit, en couleur d'accent.
- (void)appendActionLink:(NSString *)title request:(NSString *)request
{
    NSURLComponents *c = [[NSURLComponents alloc] init];
    c.scheme = MGLinkScheme;
    c.host = @"edit";
    c.path = [@"/" stringByAppendingString:request];
    [self append:title attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
                                    NSForegroundColorAttributeName: [NSColor controlAccentColor],
                                    NSLinkAttributeName: c.URL}];
}

- (void)renderFamily:(MGFamilyInfo *)family person:(MGPerson *)person
{
    BOOL hasParents = NO, hasFather = NO, hasMother = NO;
    for (MGParentFamily *pf in family.parentFamilies) if (pf.fatherHandle || pf.motherHandle) hasParents = YES;
    MGParentFamily *main = family.parentFamilies.firstObject;
    hasFather = main.fatherHandle != nil;
    hasMother = main.motherHandle != nil;
    if (!hasParents && !family.siblings.count && !family.unions.count && !self.editable) return;
    if (![self appendSection:@"famille" title:@"Famille"]) return;

    MGGrampsDatabase *db = self.session.database;
    for (MGParentFamily *pf in family.parentFamilies) {
        for (NSUInteger i = 0; i < 2; i++) {
            NSString *h = i == 0 ? pf.fatherHandle : pf.motherHandle;
            if (!h) continue;
            [self appendLabel:i == 0 ? @"Père" : @"Mère"];
            [self appendPerson:h withLife:YES];
            NSString *filiation = [MGFactDescriber filiationLabel:(i == 0 ? pf.fatherRelation : pf.motherRelation) gender:person.gender];
            if (filiation) [self append:[NSString stringWithFormat:@" — %@", filiation] attributes:self.secondary];
            [self newParagraph:self.lineStyle];
        }
    }
    for (MGSibling *s in family.siblings) {
        MGPerson *sp = [db personWithHandle:s.personHandle];
        NSString *label = [MGFactDescriber siblingLabelForGender:sp.gender half:s.isHalf];
        [self appendLabel:[label stringByReplacingCharactersInRange:NSMakeRange(0, 1) withString:[label substringToIndex:1].uppercaseString]];
        [self appendPerson:s.personHandle withLife:YES];
        [self newParagraph:self.lineStyle];
    }
    BOOL firstUnion = YES;
    for (MGUnion *u in family.unions) {
        MGPerson *spouse = u.spouseHandle ? [db personWithHandle:u.spouseHandle] : nil;
        if (!firstUnion || family.siblings.count || hasParents) {
            // Espace avant chaque union (sauf en tête de section).
            NSRange last = [_text.string paragraphRangeForRange:NSMakeRange(_text.length - 1, 0)];
            NSMutableParagraphStyle *ps = [[_text attribute:NSParagraphStyleAttributeName atIndex:last.location effectiveRange:NULL] mutableCopy];
            ps.paragraphSpacing = 10;
            [_text addAttribute:NSParagraphStyleAttributeName value:ps range:last];
        }
        firstUnion = NO;
        [self appendLabel:[MGFactDescriber spouseLabelForGender:spouse ? spouse.gender : MGGenderUnknown]];
        if (u.spouseHandle) [self appendPerson:u.spouseHandle withLife:YES];
        else [self append:@"inconnu" attributes:self.secondary];
        [self newParagraph:self.lineStyle];
        if (u.marriage) {
            NSString *line = [self datePlaceOfEvent:u.marriage.event];
            if (line.length) {
                [self append:[NSString stringWithFormat:@"%@ : ", u.marriage.type.localizedName ?: @"Union"] attributes:self.small];
                [self append:line attributes:self.small];
                [self newParagraph:[self paragraphWithSpacingBefore:0 after:3 indent:14]];
            }
        }
        BOOL isFather = [u.family.fatherHandle isEqualToString:person.handle];
        for (MGChildRef *cr in u.family.childRefs) {
            MGPerson *child = [db personWithHandle:cr.ref];
            [self append:@"• " attributes:self.secondary];
            [self appendPerson:cr.ref withLife:YES];
            NSString *filiation = [MGFactDescriber filiationLabel:(isFather ? cr.fatherRelation : cr.motherRelation) gender:child.gender];
            if (filiation) [self append:[NSString stringWithFormat:@" — %@", filiation] attributes:self.secondary];
            [self newParagraph:[self paragraphWithSpacingBefore:0 after:2 indent:14]];
        }
        // Plusieurs unions : un lien « + enfant » sous chacune.
        if (self.editable && family.unions.count > 1) {
            [self appendActionLink:@"+ enfant" request:[@"enfant:" stringByAppendingString:u.family.handle]];
            [self newParagraph:[self paragraphWithSpacingBefore:0 after:2 indent:14]];
        }
    }
    if (self.editable) {
        // Liens d'ajout des proches.
        NSMutableArray *links = [NSMutableArray array];
        if (!hasFather) [links addObject:@[@"+ père", @"pere"]];
        if (!hasMother) [links addObject:@[@"+ mère", @"mere"]];
        [links addObject:@[@"+ conjoint", @"conjoint"]];
        if (family.unions.count <= 1) [links addObject:@[@"+ enfant", @"enfant"]];
        [links addObject:@[@"+ frère ou sœur", @"fratrie"]];
        BOOL first = YES;
        for (NSArray *l in links) {
            if (!first) [self append:@"   " attributes:self.small];
            first = NO;
            [self appendActionLink:l[0] request:l[1]];
        }
        [self newParagraph:[self paragraphWithSpacingBefore:8 after:0 indent:0]];
    }
}

#pragma mark Détails

- (void)renderDetails:(MGPerson *)person
{
    MGGrampsDatabase *db = self.session.database;
    NSMutableArray<MGNote *> *notes = [NSMutableArray array];
    for (NSString *nh in person.noteHandles) {
        MGNote *n = [db noteWithHandle:nh];
        if (n.text.length) [notes addObject:n];
    }
    if (!person.alternateNames.count && !person.attributes.count && !person.personRefs.count && !notes.count) return;
    if (![self appendSection:@"details" title:@"Détails"]) return;

    for (MGName *name in person.alternateNames) {
        [self appendLabel:name.type.localizedName.length ? name.type.localizedName : @"Autre nom"];
        [self append:[self.session.formatter displayName:name] attributes:self.body];
        [self newParagraph:self.lineStyle];
    }
    for (MGAttribute *a in person.attributes) {
        [self appendLabel:a.type.localizedName.length ? a.type.localizedName : @"Attribut"];
        [self append:a.value attributes:self.body];
        [self newParagraph:self.lineStyle];
    }
    for (MGPersonRef *ref in person.personRefs) {
        [self appendLabel:ref.relation.length ? ref.relation : @"Association"];
        [self appendPerson:ref.ref withLife:YES];
        [self newParagraph:self.lineStyle];
    }
    for (MGNote *note in notes) {
        [self append:note.text attributes:self.body];
        [self newParagraph:[self paragraphWithSpacingBefore:4 after:4 indent:0]];
    }
}

#pragma mark Chronologie

/// Icône SF Symbol à la taille du texte, teintée.
- (NSAttributedString *)symbol:(NSString *)name color:(NSColor *)color
{
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    if (!image) return [[NSAttributedString alloc] init];
    NSImageSymbolConfiguration *config = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightRegular];
    config = [config configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:color]];
    image = [image imageWithSymbolConfiguration:config];
    NSTextAttachment *att = [[NSTextAttachment alloc] init];
    att.image = image;
    att.bounds = NSMakeRect(0, -1, image.size.width, image.size.height);
    NSMutableAttributedString *s = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\u00a0" attributes:@{NSFontAttributeName: self.smallFont}]];
    return s;
}

/// Indicateurs d'actes d'un fait : transcriptions, images (barrées si le fichier manque) ou,
/// à défaut, source seule. Survol : aperçu ; clic : visionneuse.
- (void)appendActIndicatorsForFact:(MGFact *)fact style:(NSParagraphStyle *)style
{
    NSColor *brown = [NSColor systemBrownColor];
    NSDictionary *plain = @{NSFontAttributeName: self.smallFont, NSForegroundColorAttributeName: brown};
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    NSUInteger nt = fact.transcriptions.count, ni = 0, k = 0;
    for (MGFactImage *img in fact.images) if (img.media.isImage) ni++;
    for (MGNote *n in fact.transcriptions) {
        k++;
        [items addObject:@{@"symbol": @"doc.text",
                           @"title": nt > 1 ? [NSString stringWithFormat:@"transcription %lu", (unsigned long)k] : @"transcription",
                           @"ref": [MGActReference referenceWithFact:fact image:nil note:n]}];
    }
    k = 0;
    for (MGFactImage *img in fact.images) {
        if (!img.media.isImage) continue;
        k++;
        BOOL missing = [self.session.actImages availabilityOfMedia:img.media] == MGMediaMissing;
        [items addObject:@{@"symbol": @"photo",
                           @"title": ni > 1 ? [NSString stringWithFormat:@"image %lu", (unsigned long)k] : @"image",
                           @"ref": [MGActReference referenceWithFact:fact image:img note:nil],
                           @"missing": @(missing)}];
    }
    if (!items.count && fact.sources.count) {
        [items addObject:@{@"symbol": @"books.vertical", @"title": @"source seule",
                           @"ref": [MGActReference referenceWithFact:fact image:nil note:nil], @"inert": @YES}];
    }
    if (!items.count) return;
    [self append:@"Acte : " attributes:plain];
    BOOL first = YES;
    for (NSDictionary *item in items) {
        if (!first) [self append:@"   " attributes:plain];
        first = NO;
        BOOL missing = [item[@"missing"] boolValue], inert = [item[@"inert"] boolValue];
        NSColor *color = missing ? [NSColor tertiaryLabelColor] : brown;
        NSMutableAttributedString *s = [[self symbol:item[@"symbol"] color:color] mutableCopy];
        NSMutableDictionary *attrs = [@{NSFontAttributeName: self.smallFont, NSForegroundColorAttributeName: color} mutableCopy];
        if (!inert) attrs[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
        if (missing) attrs[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:item[@"title"] attributes:attrs]];
        NSMutableDictionary *common = [NSMutableDictionary dictionaryWithObject:item[@"ref"] forKey:MGActAttributeName];
        if (!inert) common[NSLinkAttributeName] = [self actURL:item[@"ref"]];
        [s addAttributes:common range:NSMakeRange(0, s.length)];
        [_text appendAttributedString:s];
    }
    [self newParagraph:style];
}

#pragma mark Petite carte

typedef NS_ENUM(NSInteger, MGMapPinKind) { MGMapPinBirth, MGMapPinMarriage, MGMapPinDeath, MGMapPinOther };

static NSColor *PinColor(MGMapPinKind kind)
{
    switch (kind) {
        case MGMapPinBirth: return [NSColor systemGreenColor];
        case MGMapPinMarriage: return [NSColor systemPurpleColor];
        case MGMapPinDeath: return [NSColor colorWithWhite:0.2 alpha:1];
        case MGMapPinOther: return [NSColor systemOrangeColor];
    }
    return [NSColor systemOrangeColor];
}

static MGMapPinKind PinKind(MGFact *fact)
{
    switch (fact.type.value) {
        case MGEventTypeBirth: case MGEventTypeBaptism: case MGEventTypeChristening: return MGMapPinBirth;
        case MGEventTypeMarriage: return MGMapPinMarriage;
        case MGEventTypeDeath: case MGEventTypeBurial: case MGEventTypeCremation: return MGMapPinDeath;
        default: return MGMapPinOther;
    }
}

/// Lieux des faits de la personne (hors faits de contexte) : un repère par lieu, de la couleur du
/// premier fait qui s'y rattache (naissance, mariage, décès, autre).
- (NSArray<NSDictionary *> *)mapPinsForFacts:(NSArray<MGFact *> *)facts
{
    NSMutableArray *pins = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableDictionary *> *byPlace = [NSMutableDictionary dictionary];
    for (MGFact *f in facts) {
        if (f.origin == MGFactOriginContext || !f.placeHandle.length) continue;
        MGPlaceLocation *loc = [self.session.placeLocator locationOfPlace:f.placeHandle];
        if (!loc) continue;
        NSString *title = [self.session.formatter displayPlaceOfEvent:f.event] ?: @"";
        NSMutableDictionary *pin = byPlace[f.placeHandle];
        NSString *label = [MGFactDescriber titleForFact:f relativeGender:MGGenderUnknown];
        if (pin) {
            [pin[@"facts"] addObject:label];
            continue;
        }
        pin = [@{@"location": loc, @"kind": @(PinKind(f)), @"title": title, @"facts": [NSMutableArray arrayWithObject:label]} mutableCopy];
        byPlace[f.placeHandle] = pin;
        [pins addObject:pin];
    }
    return pins;
}

/// Petite carte carrée et sa légende, dans la cellule de droite de l'en-tête.
- (void)appendMapForPerson:(MGPerson *)person pins:(NSArray<NSDictionary *> *)pins side:(CGFloat)side cell:(NSTextTableBlock *)cell
{
    CGFloat width = side;
    NSSize size = NSMakeSize(side, side);
    NSMutableParagraphStyle *cellStyle = [[NSMutableParagraphStyle alloc] init];
    cellStyle.textBlocks = @[cell];
    BOOL dark = [[self.view.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
                 isEqualToString:NSAppearanceNameDarkAqua];
    // Zone : celle de la base, gardée tant qu'elle contient tous les lieux de la personne et de ses
    // parents et enfants ; sinon la plus petite région qui les contient tous.
    self.mapBox = [self.session.mapRegions boxForCoordinates:[self neighbourhoodCoordinatesOf:person pins:pins]
                                                     current:self.mapBox aspect:size.width / size.height];
    MGGeoBox box = self.mapBox;
    NSString *key = [NSString stringWithFormat:@"%@|%.0f|%d|%.3f,%.3f,%.3f,%.3f", person.handle, width, dark,
                     box.minLatitude, box.maxLatitude, box.minLongitude, box.maxLongitude];
    if (!self.mapCache) { self.mapCache = [[NSCache alloc] init]; self.mapCache.countLimit = 20; self.mapsInProgress = [NSMutableSet set]; }
    NSImage *image = [self.mapCache objectForKey:key];
    if (!image) {
        image = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect r) {
            [[NSColor quaternaryLabelColor] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:r xRadius:6 yRadius:6] fill];
            return YES;
        }];
        [self startMapSnapshotForKey:key pins:pins box:box size:size dark:dark person:person.handle];
    }
    NSTextAttachment *att = [[NSTextAttachment alloc] init];
    att.image = image;
    NSMutableAttributedString *a = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
    NSMutableArray *tip = [NSMutableArray array];
    for (NSDictionary *pin in pins) {
        MGPlaceLocation *loc = pin[@"location"];
        [tip addObject:[NSString stringWithFormat:@"%@ — %@%@", pin[@"title"], [pin[@"facts"] componentsJoinedByString:@", "],
                        loc.approximate ? @" (position approximative)" : @""]];
    }
    [tip addObject:@"Cliquer pour ouvrir la carte"];
    [a addAttribute:NSToolTipAttributeName value:[tip componentsJoinedByString:@"\n"] range:NSMakeRange(0, a.length)];
    [a addAttribute:NSLinkAttributeName value:[NSURL URLWithString:[NSString stringWithFormat:@"%@://map/%@", MGLinkScheme, person.handle]] range:NSMakeRange(0, a.length)];
    [_text appendAttributedString:a];
    NSMutableParagraphStyle *imageStyle = [cellStyle mutableCopy];
    imageStyle.paragraphSpacing = 3;
    [self newParagraph:imageStyle];

    // Légende des couleurs présentes.
    NSMutableOrderedSet *kinds = [NSMutableOrderedSet orderedSet];
    BOOL approximate = NO;
    for (NSDictionary *pin in pins) {
        [kinds addObject:pin[@"kind"]];
        approximate |= [pin[@"location"] isApproximate];
    }
    NSArray *names = @[@"naissance", @"mariage", @"décès", @"autre"];
    BOOL firstKind = YES;
    for (NSNumber *k in [kinds.array sortedArrayUsingSelector:@selector(compare:)]) {
        if (!firstKind) [self append:@"   " attributes:self.small];
        firstKind = NO;
        [self append:@"● " attributes:@{NSFontAttributeName: self.smallFont, NSForegroundColorAttributeName: PinColor(k.integerValue)}];
        [self append:names[k.integerValue] attributes:self.small];
    }
    if (approximate) [self append:@"   ◌ approximatif" attributes:self.small];
    [self newParagraph:cellStyle];
}

/// Lieux de la personne, plus ceux de la naissance et du décès de ses parents et enfants.
- (NSArray<NSValue *> *)neighbourhoodCoordinatesOf:(MGPerson *)person pins:(NSArray<NSDictionary *> *)pins
{
    NSMutableArray *coords = [NSMutableArray array];
    void (^add)(CLLocationCoordinate2D) = ^(CLLocationCoordinate2D c) {
        [coords addObject:[NSValue valueWithBytes:&c objCType:@encode(CLLocationCoordinate2D)]];
    };
    for (NSDictionary *pin in pins) add([pin[@"location"] coordinate]);
    MGFamilyGraph *graph = self.session.familyGraph;
    NSMutableArray *relatives = [NSMutableArray array];
    if ([graph fatherOf:person.handle]) [relatives addObject:[graph fatherOf:person.handle]];
    if ([graph motherOf:person.handle]) [relatives addObject:[graph motherOf:person.handle]];
    for (MGGraphUnion *u in [graph unionsOf:person.handle]) [relatives addObjectsFromArray:u.childHandles];
    MGGrampsDatabase *db = self.session.database;
    for (NSString *h in relatives) {
        MGPerson *p = [db personWithHandle:h];
        for (MGEventRef *ref in @[p.birthRef ?: (id)[NSNull null], p.deathRef ?: (id)[NSNull null]]) {
            if (![ref isKindOfClass:[MGEventRef class]]) continue;
            MGEvent *e = [db eventWithHandle:ref.ref];
            MGPlaceLocation *loc = e.placeHandle ? [self.session.placeLocator locationOfPlace:e.placeHandle] : nil;
            if (loc) add(loc.coordinate);
        }
    }
    return coords;
}

/// Fond de carte neutre : style estompé, sans points d'intérêt, couleurs très atténuées.
static NSImage *NeutralMapImage(NSImage *image, BOOL dark)
{
    CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cg) return image;
    CIImage *input = [CIImage imageWithCGImage:cg];
    CIFilter *f = [CIFilter filterWithName:@"CIColorControls"];
    [f setValue:input forKey:kCIInputImageKey];
    [f setValue:@0.18 forKey:kCIInputSaturationKey];
    [f setValue:@(dark ? -0.04 : 0.06) forKey:kCIInputBrightnessKey];
    [f setValue:@(dark ? 0.95 : 0.92) forKey:kCIInputContrastKey];
    CIImage *output = f.outputImage;
    if (!output) return image;
    CIContext *context = [CIContext contextWithOptions:nil];
    CGImageRef result = [context createCGImage:output fromRect:input.extent];
    if (!result) return image;
    NSImage *neutral = [[NSImage alloc] initWithCGImage:result size:image.size];
    CGImageRelease(result);
    return neutral;
}

- (void)startMapSnapshotForKey:(NSString *)key pins:(NSArray<NSDictionary *> *)pins box:(MGGeoBox)box size:(NSSize)size dark:(BOOL)dark person:(NSString *)handle
{
    if ([self.mapsInProgress containsObject:key]) return;
    [self.mapsInProgress addObject:key];
    MKMapSnapshotOptions *options = [[MKMapSnapshotOptions alloc] init];
    options.region = MKCoordinateRegionMake(CLLocationCoordinate2DMake((box.minLatitude + box.maxLatitude) / 2, (box.minLongitude + box.maxLongitude) / 2),
                                            MKCoordinateSpanMake(box.maxLatitude - box.minLatitude, box.maxLongitude - box.minLongitude));
    options.mapType = MKMapTypeMutedStandard;
    options.pointOfInterestFilter = [MKPointOfInterestFilter filterExcludingAllCategories];
    options.size = size;
    options.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    options.showsBuildings = NO;
    MKMapSnapshotter *snapshotter = [[MKMapSnapshotter alloc] initWithOptions:options];
    __weak typeof(self) weakSelf = self;
    [snapshotter startWithCompletionHandler:^(MKMapSnapshot *snapshot, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.mapsInProgress removeObject:key];
        if (!snapshot) return;
        NSImage *base = NeutralMapImage(snapshot.image, dark);
        NSImage *image = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect r) {
            NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:r xRadius:6 yRadius:6];
            [clip addClip];
            [base drawInRect:r];
            for (NSDictionary *pin in pins) {
                MGPlaceLocation *loc = pin[@"location"];
                NSPoint p = [snapshot pointForCoordinate:loc.coordinate];
                NSRect dot = NSMakeRect(p.x - 6, p.y - 6, 12, 12);
                NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:dot];
                if (loc.approximate) {
                    [[NSColor colorWithWhite:1 alpha:0.85] setFill];
                    [circle fill];
                    circle.lineWidth = 2.5;
                    [PinColor([pin[@"kind"] integerValue]) setStroke];
                    [circle stroke];
                } else {
                    [PinColor([pin[@"kind"] integerValue]) setFill];
                    [circle fill];
                    circle.lineWidth = 2;
                    [[NSColor whiteColor] setStroke];
                    [circle stroke];
                }
            }
            return YES;
        }];
        [strongSelf.mapCache setObject:image forKey:key];
        if ([strongSelf.currentHandle isEqualToString:handle]) {
            NSPoint origin = strongSelf.textView.enclosingScrollView.contentView.bounds.origin;
            [strongSelf render];
            [strongSelf.textView scrollPoint:origin];
        }
    }];
}

- (void)renderChronology:(NSArray<MGFact *> *)facts person:(MGPerson *)person
{
    if (!facts.count) return;
    if (![self appendSection:@"chronologie" title:@"Chronologie"]) return;

    MGDate *birthDate = [self birthDateOf:person];
    NSTextTable *table = [[NSTextTable alloc] init];
    table.numberOfColumns = 2;
    table.collapsesBorders = YES;
    NSInteger row = 0;
    for (MGFact *fact in facts) {
        BOOL context = fact.origin == MGFactOriginContext;
        NSDictionary *main = context ? self.secondary : self.body;

        NSTextTableBlock *dateCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:row rowSpan:1 startingColumn:0 columnSpan:1];
        [dateCell setContentWidth:24 type:NSTextBlockPercentageValueType];
        [dateCell setWidth:6 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMaxXEdge];
        [dateCell setWidth:5 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMinYEdge];
        [dateCell setWidth:5 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMaxYEdge];
        dateCell.verticalAlignment = NSTextBlockTopAlignment;
        NSTextTableBlock *bodyCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:row rowSpan:1 startingColumn:1 columnSpan:1];
        [bodyCell setWidth:5 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMinYEdge];
        [bodyCell setWidth:5 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding edge:NSMaxYEdge];
        bodyCell.verticalAlignment = NSTextBlockTopAlignment;
        if (row > 0) {
            for (NSTextTableBlock *cell in @[dateCell, bodyCell]) {
                [cell setWidth:0.5 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockBorder edge:NSMinYEdge];
                [cell setBorderColor:[NSColor separatorColor] forEdge:NSMinYEdge];
            }
        }
        NSMutableParagraphStyle *dateStyle = [[NSMutableParagraphStyle alloc] init];
        dateStyle.textBlocks = @[dateCell];
        NSMutableParagraphStyle *bodyStyle = [[NSMutableParagraphStyle alloc] init];
        bodyStyle.textBlocks = @[bodyCell];
        bodyStyle.paragraphSpacing = 1;

        // Colonne date
        NSString *date = [self.session.formatter stringFromDate:fact.date];
        [self append:date.length ? date : @"—" attributes:context ? self.small : self.secondary];
        [self newParagraph:dateStyle];

        // Titre, âge, lieu
        MGPerson *relative = fact.relativeHandle ? [self.session.database personWithHandle:fact.relativeHandle] : nil;
        [self append:[MGFactDescriber titleForFact:fact relativeGender:relative.gender]
          attributes:context ? self.secondary : self.strong];
        if (context && fact.relativeHandle) {
            [self append:@" " attributes:main];
            [self appendPerson:fact.relativeHandle withLife:NO];
        }
        BOOL showAge = fact.isPrimary && !(fact.type.value == MGEventTypeBirth && fact.origin == MGFactOriginPersonal);
        NSString *age = showAge ? [MGFactDescriber ageFromDate:birthDate toDate:fact.date] : nil;
        if (age) [self append:[NSString stringWithFormat:@" · %@", age] attributes:self.secondary];
        [self newParagraph:bodyStyle];

        NSString *place = [self.session.formatter displayPlaceOfEvent:fact.event];
        if (place.length) {
            [self append:place attributes:main];
            [self newParagraph:bodyStyle];
        }
        if (fact.eventDescription.length) {
            [self append:fact.eventDescription attributes:self.secondary];
            [self newParagraph:bodyStyle];
        }

        // Personnes liées : conjoint, puis autres participants avec leur rôle.
        if (fact.spouseHandle) {
            [self append:@"avec " attributes:self.secondary];
            [self appendPerson:fact.spouseHandle withLife:NO];
            [self newParagraph:bodyStyle];
        }
        for (MGFactParticipant *p in fact.participants) {
            if ([p.personHandle isEqualToString:fact.spouseHandle ?: @""]) continue;
            if (context) continue;
            NSString *role = p.role.localizedName.length ? p.role.localizedName : @"Personne";
            if (p.role.value == MGEventRolePrimary || p.role.value == MGEventRoleFamily) role = @"Principal";
            [self appendLabel:role];
            [self appendPerson:p.personHandle withLife:NO];
            [self newParagraph:bodyStyle];
        }

        // Sources et actes : source, n° d'acte, dépôt et cote, sans navigation.
        if (!context) {
            for (MGFactSource *s in fact.sources) {
                NSMutableArray *parts = [NSMutableArray array];
                if (s.source.title.length) [parts addObject:s.source.title];
                if (s.page.length) [parts addObject:s.page];
                NSMutableString *line = [NSMutableString stringWithFormat:@"Source : %@", [parts componentsJoinedByString:@", "]];
                if (s.repository.name.length) {
                    [line appendFormat:@" — %@", s.repository.name];
                    if (s.callNumber.length) [line appendFormat:@", cote %@", s.callNumber];
                } else if (s.callNumber.length) {
                    [line appendFormat:@" — cote %@", s.callNumber];
                }
                [self append:line attributes:self.small];
                [self newParagraph:bodyStyle];
            }
            [self appendActIndicatorsForFact:fact style:bodyStyle];
            for (MGNote *n in fact.notes) {
                NSString *t = n.text.length > 300 ? [[n.text substringToIndex:300] stringByAppendingString:@"…"] : n.text;
                [self append:t attributes:self.small];
                [self newParagraph:bodyStyle];
            }
        }
        row++;
    }
    [self newParagraph:[self paragraphWithSpacingBefore:0 after:0 indent:0]];
}

@end
