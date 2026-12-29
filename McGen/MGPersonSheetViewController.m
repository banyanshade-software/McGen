//
//  MGPersonSheetViewController.m
//  McGen
//

#import "MGPersonSheetViewController.h"
#import "MGGrampsEnums.h"

@interface MGFlippedView : NSView
@end
@implementation MGFlippedView
- (BOOL)isFlipped { return YES; }
@end

@interface MGPersonSheetViewController ()
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) NSStackView *stack;
@end

@implementation MGPersonSheetViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) _session = session;
    return self;
}

- (void)loadView
{
    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = YES;
    scroll.backgroundColor = [NSColor textBackgroundColor];

    MGFlippedView *document = [[MGFlippedView alloc] init];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    self.stack = [[NSStackView alloc] init];
    self.stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.stack.alignment = NSLayoutAttributeLeading;
    self.stack.spacing = 6;
    self.stack.edgeInsets = NSEdgeInsetsMake(20, 24, 20, 24);
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [document addSubview:self.stack];
    scroll.documentView = document;

    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor],
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [self.stack.leadingAnchor constraintEqualToAnchor:document.leadingAnchor],
        [self.stack.trailingAnchor constraintEqualToAnchor:document.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:document.topAnchor],
        [self.stack.bottomAnchor constraintEqualToAnchor:document.bottomAnchor],
    ]];
    self.view = scroll;
}

#pragma mark - Construction

- (NSTextField *)label:(NSString *)text font:(NSFont *)font color:(NSColor *)color
{
    NSTextField *l = [NSTextField wrappingLabelWithString:text];
    l.font = font;
    l.textColor = color;
    l.selectable = YES;
    return l;
}

- (void)addSection:(NSString *)title
{
    NSTextField *l = [self label:title.localizedUppercaseString
                            font:[NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]
                           color:[NSColor secondaryLabelColor]];
    [self.stack addArrangedSubview:l];
    [self.stack setCustomSpacing:4 afterView:l];
    NSView *previous = self.stack.arrangedSubviews.count > 1 ? self.stack.arrangedSubviews[self.stack.arrangedSubviews.count - 2] : nil;
    if (previous) [self.stack setCustomSpacing:16 afterView:previous];
}

- (void)addPersonLink:(NSString *)handle prefix:(nullable NSString *)prefix
{
    MGPersonSummary *s = [self.session summaryForHandle:handle];
    if (!s) return;
    NSString *life = [MGTreeSession lifeSpanForSummary:s];
    NSString *title = [MGTreeSession displayNameForSummary:s];
    if (life.length) title = [title stringByAppendingFormat:@" (%@)", life];

    NSButton *link = [NSButton buttonWithTitle:title target:self action:@selector(linkClicked:)];
    link.bordered = NO;
    link.identifier = handle;
    link.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSForegroundColorAttributeName: [NSColor linkColor],
        NSFontAttributeName: [NSFont systemFontOfSize:[NSFont systemFontSize]],
    }];
    link.toolTip = s.grampsID;

    if (prefix.length) {
        NSTextField *p = [self label:prefix font:[NSFont systemFontOfSize:[NSFont systemFontSize]] color:[NSColor secondaryLabelColor]];
        NSStackView *row = [NSStackView stackViewWithViews:@[p, link]];
        row.spacing = 4;
        [self.stack addArrangedSubview:row];
    } else {
        [self.stack addArrangedSubview:link];
    }
}

- (void)linkClicked:(NSButton *)sender
{
    if (self.personChosen && sender.identifier) self.personChosen(sender.identifier);
}

- (NSString *)placeTitle:(NSString *)placeHandle
{
    NSMutableArray *parts = [NSMutableArray array];
    NSString *h = placeHandle;
    NSMutableSet *seen = [NSMutableSet set];
    while (h && ![seen containsObject:h] && parts.count < 6) {
        [seen addObject:h];
        MGPlace *p = [self.session.database placeWithHandle:h];
        if (!p) break;
        if (p.name.length) [parts addObject:p.name];
        h = p.enclosingPlaceHandle;
    }
    return [parts componentsJoinedByString:@", "];
}

- (void)addEventLine:(MGEventRef *)ref label:(NSString *)label
{
    MGEvent *event = [self.session.database eventWithHandle:ref.ref];
    if (!event) return;
    NSMutableArray *parts = [NSMutableArray array];
    if (event.date.localizedString.length) [parts addObject:event.date.localizedString];
    if (event.placeHandle) {
        NSString *place = [self placeTitle:event.placeHandle];
        if (place.length) [parts addObject:place];
    }
    if (!parts.count) return;
    NSTextField *l = [self label:[NSString stringWithFormat:@"%@ : %@", label, [parts componentsJoinedByString:@", "]]
                            font:[NSFont systemFontOfSize:[NSFont systemFontSize]] color:[NSColor labelColor]];
    [self.stack addArrangedSubview:l];
}

#pragma mark - Affichage

- (void)showPerson:(NSString *)handle
{
    [self view];
    for (NSView *v in [self.stack.arrangedSubviews copy]) {
        [self.stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    MGGrampsDatabase *db = self.session.database;
    MGPerson *person = handle ? [db personWithHandle:handle] : nil;
    if (!person) {
        [self.stack addArrangedSubview:[self label:@"Aucune personne sélectionnée."
                                              font:[NSFont systemFontOfSize:[NSFont systemFontSize]]
                                             color:[NSColor secondaryLabelColor]]];
        return;
    }
    MGPersonSummary *summary = [self.session summaryForHandle:handle];

    // En-tête
    [self.stack addArrangedSubview:[self label:[MGTreeSession displayNameForSummary:summary]
                                          font:[NSFont systemFontOfSize:22 weight:NSFontWeightSemibold]
                                         color:[NSColor labelColor]]];
    NSString *gender = @{@(MGGenderMale): @"Homme", @(MGGenderFemale): @"Femme", @(MGGenderOther): @"Autre"}[@(person.gender)] ?: @"Sexe inconnu";
    NSTextField *sub = [self label:[NSString stringWithFormat:@"%@ · %@", gender, person.grampsID]
                              font:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]] color:[NSColor secondaryLabelColor]];
    [self.stack addArrangedSubview:sub];
    [self.stack setCustomSpacing:12 afterView:sub];
    if (person.birthRef) [self addEventLine:person.birthRef label:@"Naissance"];
    if (person.deathRef) [self addEventLine:person.deathRef label:@"Décès"];

    // Parents et fratrie
    NSMutableOrderedSet *siblings = [NSMutableOrderedSet orderedSet];
    BOOL parentsShown = NO;
    for (NSString *fh in person.parentFamilyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        if (!family) continue;
        if (!parentsShown && (family.fatherHandle || family.motherHandle)) {
            [self addSection:@"Parents"];
            parentsShown = YES;
        }
        if (family.fatherHandle) [self addPersonLink:family.fatherHandle prefix:nil];
        if (family.motherHandle) [self addPersonLink:family.motherHandle prefix:nil];
        for (NSString *child in family.childHandles) {
            if (![child isEqualToString:handle]) [siblings addObject:child];
        }
    }
    if (siblings.count) {
        [self addSection:@"Frères et sœurs"];
        for (NSString *s in siblings) [self addPersonLink:s prefix:nil];
    }

    // Unions et enfants
    for (NSString *fh in person.familyHandles) {
        MGFamily *family = [db familyWithHandle:fh];
        if (!family) continue;
        NSString *spouse = [family spouseHandleOf:handle];
        [self addSection:spouse ? @"Conjoint" : @"Union (conjoint inconnu)"];
        if (spouse) [self addPersonLink:spouse prefix:nil];
        for (MGEventRef *ref in family.eventRefs) {
            MGEvent *e = [db eventWithHandle:ref.ref];
            if (e.type.value == MGEventTypeMarriage) [self addEventLine:ref label:@"Mariage"];
        }
        if (family.childHandles.count) {
            NSTextField *l = [self label:@"Enfants :" font:[NSFont systemFontOfSize:[NSFont systemFontSize]] color:[NSColor secondaryLabelColor]];
            [self.stack addArrangedSubview:l];
            for (NSString *child in family.childHandles) [self addPersonLink:child prefix:@"  •"];
        }
    }

    [((NSScrollView *)self.view).documentView scrollPoint:NSZeroPoint];
}

@end
