//
//  MGMapViewController.m
//  McGen
//

#import "MGMapViewController.h"
#import <MapKit/MapKit.h>
#import "MGGrampsType.h"

static NSString *const MGMapScopeKey = @"MGMapScope";
static NSString *const MGMapCategoriesKey = @"MGMapCategories";

/// Un lieu sur la carte.
@interface MGMapPlaceAnnotation : NSObject <MKAnnotation>
@property (nonatomic, strong) MGMapPlace *place;
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, copy) NSString *fullName;
@property (nonatomic, readonly) MGMapCategory dominantCategory;
@end

@implementation MGMapPlaceAnnotation
- (CLLocationCoordinate2D)coordinate { return self.place.coordinate; }
- (MGMapCategory)dominantCategory
{
    NSUInteger counts[5] = {0};
    for (MGMapEvent *e in self.place.events) for (int i = 0; i < 5; i++) if (e.category == (1u << i)) counts[i]++;
    int best = 0;
    for (int i = 1; i < 5; i++) if (counts[i] > counts[best]) best = i;
    return 1u << best;
}
@end

@interface MGMapViewController () <MKMapViewDelegate, NSTextViewDelegate, NSPopoverDelegate>
@property (nonatomic, strong) MGTreeSession *session;
@property (nonatomic, strong) MKMapView *mapView;
@property (nonatomic, strong) NSPopUpButton *scopePopup;
@property (nonatomic, strong) NSSegmentedControl *categoryControl;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, copy, nullable) NSString *personHandle;
@property (nonatomic, readwrite) NSArray<MGMapPlace *> *places;
@property (nonatomic, readwrite) NSString *statusText;
@property (nonatomic) BOOL needsReload;
@property (nonatomic) BOOL needsFit;
@property (nonatomic, strong, nullable) NSPopover *popover;
@end

@implementation MGMapViewController

- (instancetype)initWithSession:(MGTreeSession *)session
{
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _session = session;
        _places = @[];
        _statusText = @"";
        NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
        _scope = [d objectForKey:MGMapScopeKey] ? MIN(MAX([d integerForKey:MGMapScopeKey], 0), MGMapScopeAncestorsAndDescendants) : MGMapScopeAll;
        _categories = [d objectForKey:MGMapCategoriesKey] ? ([d integerForKey:MGMapCategoriesKey] & MGMapCategoryAll) : MGMapCategoryAll;
        _needsReload = YES;
        _needsFit = YES;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(sessionDidReload:)
                                                     name:MGTreeSessionDidReloadNotification object:session];
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

+ (NSColor *)colorForCategory:(MGMapCategory)category
{
    switch (category) {
        case MGMapCategoryBirth: return [NSColor systemGreenColor];
        case MGMapCategoryMarriage: return [NSColor systemPurpleColor];
        case MGMapCategoryDeath: return [NSColor colorWithWhite:0.25 alpha:1];
        case MGMapCategoryResidence: return [NSColor systemBlueColor];
        default: return [NSColor systemOrangeColor];
    }
}

static NSImage *Dot(NSColor *color)
{
    return [NSImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [color setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(r, 0.5, 0.5)] fill];
        return YES;
    }];
}

#pragma mark Vue

- (void)loadView
{
    NSView *root = [[NSView alloc] init];
    self.mapView = [[MKMapView alloc] init];
    self.mapView.delegate = self;
    self.mapView.mapType = MKMapTypeMutedStandard;
    self.mapView.pointOfInterestFilter = [MKPointOfInterestFilter filterExcludingAllCategories];
    self.mapView.showsZoomControls = YES;
    self.mapView.showsCompass = NO;
    [self.mapView registerClass:[MKMarkerAnnotationView class] forAnnotationViewWithReuseIdentifier:@"place"];
    [self.mapView registerClass:[MKMarkerAnnotationView class] forAnnotationViewWithReuseIdentifier:MKMapViewDefaultClusterAnnotationViewReuseIdentifier];

    self.scopePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    self.scopePopup.controlSize = NSControlSizeSmall;
    self.scopePopup.font = [NSFont systemFontOfSize:11];
    self.scopePopup.target = self;
    self.scopePopup.action = @selector(scopeChosen:);

    NSArray *labels = @[@"Naissances", @"Unions", @"Décès", @"Résidences", @"Autres"];
    self.categoryControl = [NSSegmentedControl segmentedControlWithLabels:labels trackingMode:NSSegmentSwitchTrackingSelectAny
                                                                   target:self action:@selector(categoriesChanged:)];
    self.categoryControl.controlSize = NSControlSizeSmall;
    self.categoryControl.font = [NSFont systemFontOfSize:11];
    for (NSInteger i = 0; i < 5; i++) {
        [self.categoryControl setImage:Dot([MGMapViewController colorForCategory:1u << i]) forSegment:i];
        [self.categoryControl setImageScaling:NSImageScaleNone forSegment:i];
    }
    self.categoryControl.segmentStyle = NSSegmentStyleRounded;

    self.statusLabel = [NSTextField labelWithString:@""];
    self.statusLabel.font = [NSFont systemFontOfSize:11];
    self.statusLabel.textColor = [NSColor secondaryLabelColor];
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    NSStackView *bar = [NSStackView stackViewWithViews:@[self.scopePopup, self.categoryControl]];
    bar.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    bar.spacing = 8;
    bar.detachesHiddenViews = YES;
    [self.scopePopup setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self.scopePopup.widthAnchor constraintGreaterThanOrEqualToConstant:150].active = YES;
    [self.scopePopup.widthAnchor constraintLessThanOrEqualToConstant:320].active = YES;

    for (NSView *v in @[self.mapView, bar, self.statusLabel]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:root.topAnchor constant:6],
        [bar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:8],
        [bar.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-8],
        [self.mapView.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:6],
        [self.mapView.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [self.mapView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [self.mapView.heightAnchor constraintGreaterThanOrEqualToConstant:200],
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.mapView.bottomAnchor constant:4],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:10],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-10],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-5],
    ]];
    self.view = root;
    [self updateControls];
}

- (void)viewWillAppear
{
    [super viewWillAppear];
    if (self.needsReload) [self reload];
}

- (BOOL)isShown { return self.isViewLoaded && self.view.window && !self.view.hiddenOrHasHiddenAncestor; }

- (void)sessionDidReload:(NSNotification *)note
{
    self.needsReload = YES;
    if (self.isShown) [self reload];
}

#pragma mark Filtres

- (BOOL)scopeUsesPerson { return self.scope >= MGMapScopePerson && self.scope <= MGMapScopeAncestorsAndDescendants; }

- (void)updateControls
{
    if (!self.isViewLoaded) return;
    NSString *name = self.personHandle ? [MGTreeSession displayNameForSummary:[self.session summaryForHandle:self.personHandle]] : @"la personne active";
    NSMenu *menu = [[NSMenu alloc] init];
    NSArray *titles = @[@"Toute la base", name,
                        [NSString stringWithFormat:@"Ancêtres de %@", name],
                        [NSString stringWithFormat:@"Descendants de %@", name],
                        [NSString stringWithFormat:@"Ancêtres et descendants de %@", name]];
    NSMenuItem *selected = nil;
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        NSMenuItem *item = [menu addItemWithTitle:titles[i] action:nil keyEquivalent:@""];
        item.tag = i;
        if (i == self.scope) selected = item;
        if (i == 0) [menu addItem:[NSMenuItem separatorItem]];
    }
    MGGrampsDatabase *db = self.session.database;
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *h in [db handlesOfKind:MGObjectKindTag]) {
        NSDictionary *t = [db JSONForHandle:h kind:MGObjectKindTag error:NULL];
        if (t) [tags addObject:t];
    }
    [tags sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"priority"] compare:b[@"priority"]]; }];
    if (tags.count) {
        [menu addItem:[NSMenuItem separatorItem]];
        for (NSDictionary *t in tags) {
            NSMenuItem *item = [menu addItemWithTitle:[NSString stringWithFormat:@"Étiquette « %@ »", t[@"name"] ?: @"?"] action:nil keyEquivalent:@""];
            item.tag = MGMapScopeTag;
            item.representedObject = t[@"handle"];
            if (self.scope == MGMapScopeTag && [self.tagHandle isEqualToString:t[@"handle"]]) selected = item;
        }
    }
    self.scopePopup.menu = menu;
    if (!selected) { _scope = MGMapScopeAll; selected = menu.itemArray.firstObject; }
    [self.scopePopup selectItem:selected];
    for (NSInteger i = 0; i < 5; i++) [self.categoryControl setSelected:(self.categories & (1u << i)) != 0 forSegment:i];
}

- (void)scopeChosen:(NSPopUpButton *)sender
{
    NSMenuItem *item = sender.selectedItem;
    self.tagHandle = item.representedObject;
    self.scope = item.tag;
}

- (void)categoriesChanged:(NSSegmentedControl *)sender
{
    MGMapCategory c = 0;
    for (NSInteger i = 0; i < 5; i++) if ([sender isSelectedForSegment:i]) c |= 1u << i;
    self.categories = c;
}

- (void)setScope:(MGMapScope)scope
{
    _scope = scope;
    if (scope <= MGMapScopeAncestorsAndDescendants) [[NSUserDefaults standardUserDefaults] setInteger:scope forKey:MGMapScopeKey];
    self.needsFit = YES;
    [self reloadIfShown];
}

- (void)setCategories:(MGMapCategory)categories
{
    _categories = categories & MGMapCategoryAll;
    [[NSUserDefaults standardUserDefaults] setInteger:_categories forKey:MGMapCategoriesKey];
    [self reloadIfShown];
}

- (void)showPerson:(NSString *)handle
{
    if ([handle isEqualToString:self.personHandle ?: @""]) return;
    self.personHandle = handle;
    if (self.scopeUsesPerson) {
        self.needsFit = YES;
        [self reloadIfShown];
    } else if (self.isViewLoaded) {
        [self updateControls];
    }
}

- (void)reloadIfShown
{
    self.needsReload = YES;
    if (self.isShown || !self.isViewLoaded) [self reload];
}

/// Personnes retenues ; nil = toute la base.
- (nullable NSSet<NSString *> *)filterPersons
{
    MGFamilyGraph *graph = self.session.familyGraph;
    NSString *h = self.personHandle;
    switch (self.scope) {
        case MGMapScopeAll: return nil;
        case MGMapScopePerson: return h ? [NSSet setWithObject:h] : [NSSet set];
        case MGMapScopeAncestors: return h ? [MGMapIndex ancestorsOf:h inGraph:graph] : [NSSet set];
        case MGMapScopeDescendants: return h ? [MGMapIndex descendantsOf:h inGraph:graph] : [NSSet set];
        case MGMapScopeAncestorsAndDescendants: {
            if (!h) return [NSSet set];
            NSMutableSet *s = [[MGMapIndex ancestorsOf:h inGraph:graph] mutableCopy];
            [s unionSet:[MGMapIndex descendantsOf:h inGraph:graph]];
            return s;
        }
        case MGMapScopeTag: {
            NSMutableSet *s = [NSMutableSet set];
            for (MGPersonSummary *p in self.session.sortedSummaries) if ([p.tagHandles containsObject:self.tagHandle ?: @""]) [s addObject:p.handle];
            return s;
        }
    }
    return nil;
}

#pragma mark Données

- (void)reload
{
    self.needsReload = NO;
    MGMapIndex *index = self.session.mapIndex;
    NSSet *persons = [self filterPersons];
    self.places = [index placesForPersons:persons categories:self.categories];
    NSUInteger events = 0;
    for (MGMapPlace *p in self.places) events += p.events.count;
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"%lu lieu%@", (unsigned long)self.places.count, self.places.count > 1 ? @"x" : @""]];
    [parts addObject:[NSString stringWithFormat:@"%lu événement%@", (unsigned long)events, events > 1 ? @"s" : @""]];
    if (index.lastUnlocatedCount)
        [parts addObject:[NSString stringWithFormat:@"%lu sans coordonnées", (unsigned long)index.lastUnlocatedCount]];
    if (persons) [parts addObject:[NSString stringWithFormat:@"%lu personne%@ retenue%@", (unsigned long)persons.count, persons.count > 1 ? @"s" : @"", persons.count > 1 ? @"s" : @""]];
    self.statusText = [parts componentsJoinedByString:@" · "];
    if (!self.isViewLoaded) return;
    [self updateControls];
    self.statusLabel.stringValue = self.statusText;
    [self.popover close];
    [self.mapView removeAnnotations:self.mapView.annotations];
    NSMutableArray *annotations = [NSMutableArray arrayWithCapacity:self.places.count];
    MGDisplayFormatter *f = self.session.formatter;
    for (MGMapPlace *p in self.places) {
        MGMapPlaceAnnotation *a = [[MGMapPlaceAnnotation alloc] init];
        a.place = p;
        MGPlace *place = [self.session.database placeWithHandle:p.placeHandle];
        a.title = place.name.length ? place.name : @"?";
        a.fullName = [f displayPlace:place date:nil];
        a.subtitle = [NSString stringWithFormat:@"%lu événement%@", (unsigned long)p.events.count, p.events.count > 1 ? @"s" : @""];
        [annotations addObject:a];
    }
    [self.mapView addAnnotations:annotations];
    if (self.needsFit && annotations.count) {
        self.needsFit = NO;
        [self fitAnnotations:annotations animated:self.isShown];
    }
}

/// Cadre des lieux, 2 % des points extrêmes écartés de chaque côté quand ils sont nombreux.
- (void)fitAnnotations:(NSArray<MGMapPlaceAnnotation *> *)annotations animated:(BOOL)animated
{
    NSMutableArray<NSNumber *> *lats = [NSMutableArray array], *lons = [NSMutableArray array];
    for (MGMapPlaceAnnotation *a in annotations) { [lats addObject:@(a.coordinate.latitude)]; [lons addObject:@(a.coordinate.longitude)]; }
    [lats sortUsingSelector:@selector(compare:)];
    [lons sortUsingSelector:@selector(compare:)];
    NSUInteger n = lats.count, cut = n >= 50 ? n / 50 : 0;
    double la0 = lats[cut].doubleValue, la1 = lats[n - 1 - cut].doubleValue;
    double lo0 = lons[cut].doubleValue, lo1 = lons[n - 1 - cut].doubleValue;
    double dla = MAX((la1 - la0) * 1.15, 0.2), dlo = MAX((lo1 - lo0) * 1.15, 0.2);
    MKCoordinateRegion region = MKCoordinateRegionMake(CLLocationCoordinate2DMake((la0 + la1) / 2, (lo0 + lo1) / 2),
                                                       MKCoordinateSpanMake(MIN(dla, 170), MIN(dlo, 360)));
    [self.mapView setRegion:[self.mapView regionThatFits:region] animated:animated];
}

- (void)zoomBy:(double)factor
{
    MKCoordinateRegion r = self.mapView.region;
    r.span.latitudeDelta = MIN(MAX(r.span.latitudeDelta * factor, 0.002), 170);
    r.span.longitudeDelta = MIN(MAX(r.span.longitudeDelta * factor, 0.002), 360);
    [self.mapView setRegion:[self.mapView regionThatFits:r] animated:YES];
}

- (void)fitToPlaces
{
    NSArray *annotations = [self.mapView.annotations filteredArrayUsingPredicate:
                            [NSPredicate predicateWithBlock:^BOOL(id a, NSDictionary *b) { return [a isKindOfClass:[MGMapPlaceAnnotation class]]; }]];
    if (annotations.count) [self fitAnnotations:annotations animated:YES];
}

#pragma mark Carte

- (MKAnnotationView *)mapView:(MKMapView *)mapView viewForAnnotation:(id<MKAnnotation>)annotation
{
    if ([annotation isKindOfClass:[MKClusterAnnotation class]]) {
        MKClusterAnnotation *cluster = annotation;
        MKMarkerAnnotationView *v = (MKMarkerAnnotationView *)[mapView dequeueReusableAnnotationViewWithIdentifier:MKMapViewDefaultClusterAnnotationViewReuseIdentifier forAnnotation:annotation];
        NSUInteger events = 0;
        for (MGMapPlaceAnnotation *a in cluster.memberAnnotations) events += a.place.events.count;
        v.glyphText = events > 999 ? [NSString stringWithFormat:@"%luk", (unsigned long)(events / 1000)] : [NSString stringWithFormat:@"%lu", (unsigned long)events];
        v.markerTintColor = [NSColor systemIndigoColor];
        v.canShowCallout = NO;
        v.titleVisibility = MKFeatureVisibilityHidden;
        v.subtitleVisibility = MKFeatureVisibilityHidden;
        v.displayPriority = MKFeatureDisplayPriorityDefaultHigh;
        v.toolTip = [NSString stringWithFormat:@"%lu lieux, %lu événements — cliquer pour %@", (unsigned long)cluster.memberAnnotations.count,
                     (unsigned long)events, @"zoomer ou lister"];
        return v;
    }
    if (![annotation isKindOfClass:[MGMapPlaceAnnotation class]]) return nil;
    MGMapPlaceAnnotation *a = annotation;
    MKMarkerAnnotationView *v = (MKMarkerAnnotationView *)[mapView dequeueReusableAnnotationViewWithIdentifier:@"place" forAnnotation:annotation];
    v.clusteringIdentifier = @"place";
    NSColor *color = [MGMapViewController colorForCategory:a.dominantCategory];
    v.markerTintColor = a.place.isApproximate ? [color colorWithAlphaComponent:0.5] : color;
    v.glyphText = a.place.events.count > 1 ? [NSString stringWithFormat:@"%lu", (unsigned long)a.place.events.count] : nil;
    v.glyphImage = nil;
    v.titleVisibility = MKFeatureVisibilityAdaptive;
    v.subtitleVisibility = MKFeatureVisibilityHidden;
    v.canShowCallout = NO;
    v.toolTip = [NSString stringWithFormat:@"%@\n%@%@", a.fullName, a.subtitle, a.place.isApproximate ? @" (position approximative)" : @""];
    v.displayPriority = MIN(MKFeatureDisplayPriorityDefaultHigh, MKFeatureDisplayPriorityDefaultLow + a.place.events.count);
    return v;
}

- (void)mapView:(MKMapView *)mapView didSelectAnnotationView:(MKAnnotationView *)view
{
    id<MKAnnotation> annotation = view.annotation;
    NSArray<MGMapPlace *> *places = nil;
    if ([annotation isKindOfClass:[MKClusterAnnotation class]]) {
        NSArray *members = ((MKClusterAnnotation *)annotation).memberAnnotations;
        // Groupe étendu : on s'en rapproche ; groupe serré (même ville) : liste de ses lieux.
        MKMapRect r = MKMapRectNull;
        for (id<MKAnnotation> m in members) {
            MKMapPoint p = MKMapPointForCoordinate(m.coordinate);
            r = MKMapRectUnion(r, MKMapRectMake(p.x, p.y, 0, 0));
        }
        double meters = MKMetersBetweenMapPoints(MKMapPointMake(MKMapRectGetMinX(r), MKMapRectGetMinY(r)), MKMapPointMake(MKMapRectGetMaxX(r), MKMapRectGetMaxY(r)));
        if (meters > 3000 && mapView.region.span.latitudeDelta > 0.05) {
            [mapView deselectAnnotation:annotation animated:NO];
            [mapView setVisibleMapRect:r edgePadding:NSEdgeInsetsMake(60, 60, 60, 60) animated:YES];
            return;
        }
        NSMutableArray *list = [NSMutableArray array];
        for (MGMapPlaceAnnotation *m in members) [list addObject:m.place];
        [list sortUsingComparator:^NSComparisonResult(MGMapPlace *a, MGMapPlace *b) {
            return a.events.count == b.events.count ? NSOrderedSame : (a.events.count > b.events.count ? NSOrderedAscending : NSOrderedDescending);
        }];
        places = list;
    } else if ([annotation isKindOfClass:[MGMapPlaceAnnotation class]]) {
        places = @[((MGMapPlaceAnnotation *)annotation).place];
    }
    if (places.count) [self showPopoverForPlaces:places fromView:view];
}

- (void)mapView:(MKMapView *)mapView didDeselectAnnotationView:(MKAnnotationView *)view
{
    [self.popover close];
}

#pragma mark Liste des événements

- (NSAttributedString *)eventListForPlaces:(NSArray<MGMapPlace *> *)places
{
    MGDisplayFormatter *f = self.session.formatter;
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    NSDictionary *title = @{NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold], NSForegroundColorAttributeName: [NSColor labelColor]};
    NSDictionary *note = @{NSFontAttributeName: [NSFont systemFontOfSize:11], NSForegroundColorAttributeName: [NSColor secondaryLabelColor]};
    NSDictionary *body = @{NSFontAttributeName: [NSFont systemFontOfSize:12], NSForegroundColorAttributeName: [NSColor labelColor]};
    NSDictionary *date = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular], NSForegroundColorAttributeName: [NSColor secondaryLabelColor]};
    NSUInteger shown = 0;
    for (MGMapPlace *p in places) {
        if (s.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:body]];
        NSString *name = [f displayPlace:[self.session.database placeWithHandle:p.placeHandle] date:nil];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:name.length ? name : @"Lieu sans nom" attributes:title]];
        if (p.isApproximate)
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"  position approximative (lieu englobant)" attributes:note]];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:body]];
        for (MGMapEvent *e in p.events) {
            if (shown++ >= 400) break;
            NSString *d = e.date ? [f stringFromDate:e.date] : @"";
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\t", d.length ? d : @"—"] attributes:date]];
            NSString *type = e.customType.length ? e.customType : ([MGGrampsType localizedNameForValue:e.type grampsClass:@"EventType"] ?: @"Événement");
            NSMutableDictionary *typeAttrs = [body mutableCopy];
            typeAttrs[NSForegroundColorAttributeName] = [MGMapViewController colorForCategory:e.category];
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"● " attributes:typeAttrs]];
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:type attributes:body]];
            BOOL first = YES;
            for (NSString *h in e.personHandles) {
                [s appendAttributedString:[[NSAttributedString alloc] initWithString:first ? @" — " : @", " attributes:body]];
                first = NO;
                NSMutableDictionary *link = [body mutableCopy];
                link[NSLinkAttributeName] = [NSURL URLWithString:[@"mcgen-person:" stringByAppendingString:h]];
                NSString *pn = [MGTreeSession displayNameForSummary:[self.session summaryForHandle:h]];
                [s appendAttributedString:[[NSAttributedString alloc] initWithString:pn.length ? pn : @"?" attributes:link]];
            }
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:body]];
        }
        if (shown >= 400) {
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"…\n" attributes:note]];
            break;
        }
    }
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.tabStops = @[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:84 options:@{}]];
    ps.headIndent = 84;
    ps.paragraphSpacing = 2;
    [s addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, s.length)];
    return s;
}

- (void)showPopoverForPlaces:(NSArray<MGMapPlace *> *)places fromView:(NSView *)anchor
{
    [self.popover close];
    NSAttributedString *text = [self eventListForPlaces:places];
    CGFloat width = 420;
    NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, width, 10)];
    tv.editable = NO;
    tv.selectable = YES;
    tv.drawsBackground = NO;
    tv.textContainerInset = NSMakeSize(10, 10);
    tv.delegate = self;
    tv.linkTextAttributes = @{NSForegroundColorAttributeName: [NSColor linkColor], NSCursorAttributeName: [NSCursor pointingHandCursor]};
    [tv.textStorage setAttributedString:text];
    [tv.layoutManager ensureLayoutForTextContainer:tv.textContainer];
    CGFloat h = [tv.layoutManager usedRectForTextContainer:tv.textContainer].size.height + 20;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, width, MIN(MAX(h, 40), 380))];
    scroll.hasVerticalScroller = h > 380;
    scroll.drawsBackground = NO;
    tv.autoresizingMask = NSViewWidthSizable;
    scroll.documentView = tv;
    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = scroll;
    NSPopover *popover = [[NSPopover alloc] init];
    popover.contentViewController = vc;
    popover.contentSize = scroll.frame.size;
    popover.behavior = NSPopoverBehaviorTransient;
    popover.delegate = self;
    self.popover = popover;
    [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMaxY];
}

- (void)popoverDidClose:(NSNotification *)notification
{
    if (notification.object != self.popover) return;
    self.popover = nil;
    for (id<MKAnnotation> a in self.mapView.selectedAnnotations) [self.mapView deselectAnnotation:a animated:NO];
}

- (BOOL)textView:(NSTextView *)textView clickedOnLink:(id)link atIndex:(NSUInteger)charIndex
{
    NSString *s = [link isKindOfClass:[NSURL class]] ? [link absoluteString] : [link description];
    if (![s hasPrefix:@"mcgen-person:"]) return NO;
    NSString *handle = [s substringFromIndex:@"mcgen-person:".length];
    [self.popover close];
    if (self.personChosen) self.personChosen(handle);
    return YES;
}

@end
