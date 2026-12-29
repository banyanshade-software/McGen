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
@end

@implementation MGPersonSheetViewController {
    NSMutableAttributedString *_text;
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
        [self renderHeader:person];
        [self renderActs:[service actsForPersonHandle:person.handle facts:facts]];
        [self renderOccupations:[service occupationsForPersonHandle:person.handle facts:facts]];
        [self renderChronology:facts person:person];
        [self renderFamily:family person:person];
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

- (void)renderHeader:(MGPerson *)person
{
    NSParagraphStyle *(^style)(CGFloat) = ^NSParagraphStyle *(CGFloat after) {
        return [self paragraphWithSpacingBefore:0 after:after indent:0];
    };
    [self append:[self.session.formatter displayPerson:person] ?: @"" attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:20 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: [NSColor labelColor]}];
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
    CGFloat boxWidth = floor(MIN(MAX((self.contentWidth - 2 * gap) / 3 - 1, 80), 260));
    NSSize boxSize = NSMakeSize(boxWidth, round(boxWidth * 0.75));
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

- (void)renderFamily:(MGFamilyInfo *)family person:(MGPerson *)person
{
    BOOL hasParents = NO;
    for (MGParentFamily *pf in family.parentFamilies) if (pf.fatherHandle || pf.motherHandle) hasParents = YES;
    if (!hasParents && !family.siblings.count && !family.unions.count) return;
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
