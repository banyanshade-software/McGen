//
//  MGPersonSheetViewController.m
//  McGen
//

#import "MGPersonSheetViewController.h"
#import "MGFactDescriber.h"
#import "MGGrampsEnums.h"

static NSString *const MGCollapsedSectionsKey = @"MGSheetCollapsedSections";
static NSString *const MGLinkScheme = @"mcgen";

@interface MGPersonSheetViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSTextView *textView;
@property (nonatomic, copy, nullable) NSString *currentHandle;
@end

@implementation MGPersonSheetViewController {
    NSMutableAttributedString *_text;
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
    MGPerson *person = self.currentHandle ? [self.session.database personWithHandle:self.currentHandle] : nil;
    if (!person) {
        [self append:@"Aucune personne sélectionnée." attributes:self.secondary];
    } else {
        NSArray<MGFact *> *facts = [self.session.factService factsForPersonHandle:person.handle includeContext:YES];
        MGFamilyInfo *family = [self.session.factService familyInfoForPersonHandle:person.handle];
        [self renderHeader:person];
        [self renderFamily:family person:person];
        [self renderDetails:person];
        [self renderChronology:facts person:person];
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

- (NSImage *)photoOf:(MGPerson *)person
{
    for (MGMediaRef *ref in person.mediaRefs) {
        MGMedia *media = [self.session.database mediaWithHandle:ref.ref];
        if (!media.isImage) continue;
        NSURL *url = [self.session.database resolvedURLForMediaPath:media.path];
        NSImage *image = url.isFileURL ? [[NSImage alloc] initWithContentsOfURL:url] : nil;
        if (!image) continue;
        NSBitmapImageRep *rep = (NSBitmapImageRep *)[image.representations firstObject];
        NSSize pixels = [rep isKindOfClass:[NSBitmapImageRep class]] ? NSMakeSize(rep.pixelsWide, rep.pixelsHigh) : image.size;
        CGRect r = ref.normalizedRegion;   // origine en haut à gauche
        NSRect crop = NSMakeRect(r.origin.x * image.size.width, (1 - r.origin.y - r.size.height) * image.size.height,
                                 r.size.width * image.size.width, r.size.height * image.size.height);
        if (crop.size.width < 1 || crop.size.height < 1 || pixels.width < 1) continue;
        CGFloat side = 88;
        CGFloat scale = side / MAX(crop.size.width, crop.size.height);
        NSSize size = NSMakeSize(round(crop.size.width * scale), round(crop.size.height * scale));
        return [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect dst) {
            NSBezierPath *clip = [NSBezierPath bezierPathWithRoundedRect:dst xRadius:6 yRadius:6];
            [clip addClip];
            [image drawInRect:dst fromRect:crop operation:NSCompositingOperationSourceOver fraction:1];
            return YES;
        }];
    }
    return nil;
}

- (void)renderHeader:(MGPerson *)person
{
    NSImage *photo = [self photoOf:person];
    NSTextTable *table = nil;
    NSTextTableBlock *textCell = nil;
    if (photo) {
        table = [[NSTextTable alloc] init];
        table.numberOfColumns = 2;
        table.collapsesBorders = YES;
        NSTextTableBlock *photoCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:0 rowSpan:1 startingColumn:0 columnSpan:1];
        [photoCell setContentWidth:photo.size.width + 14 type:NSTextBlockAbsoluteValueType];
        photoCell.verticalAlignment = NSTextBlockTopAlignment;
        NSTextAttachment *att = [[NSTextAttachment alloc] init];
        att.image = photo;
        [_text appendAttributedString:[NSAttributedString attributedStringWithAttachment:att]];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.textBlocks = @[photoCell];
        [self newParagraph:ps];
        textCell = [[NSTextTableBlock alloc] initWithTable:table startingRow:0 rowSpan:1 startingColumn:1 columnSpan:1];
        textCell.verticalAlignment = NSTextBlockTopAlignment;
    }
    NSParagraphStyle *(^style)(CGFloat) = ^NSParagraphStyle *(CGFloat after) {
        NSMutableParagraphStyle *ps = [[self paragraphWithSpacingBefore:0 after:after indent:0] mutableCopy];
        if (textCell) ps.textBlocks = @[textCell];
        return ps;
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
    if (table) {
        // Fin du tableau : paragraphe vide hors bloc.
        [self newParagraph:[self paragraphWithSpacingBefore:0 after:0 indent:0]];
    }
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
            NSMutableArray *acts = [NSMutableArray array];
            if (fact.transcriptions.count) [acts addObject:fact.transcriptions.count > 1 ? [NSString stringWithFormat:@"%lu transcriptions", (unsigned long)fact.transcriptions.count] : @"transcription"];
            if (fact.images.count) [acts addObject:fact.images.count > 1 ? [NSString stringWithFormat:@"%lu images", (unsigned long)fact.images.count] : @"image"];
            if (acts.count) {
                [self append:[NSString stringWithFormat:@"Acte : %@", [acts componentsJoinedByString:@", "]] attributes:@{
                    NSFontAttributeName: self.smallFont, NSForegroundColorAttributeName: [NSColor systemBrownColor]}];
                [self newParagraph:bodyStyle];
            }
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
