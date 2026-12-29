//
//  MGActReference.m
//  McGen
//

#import "MGActReference.h"
#import "MGFactDescriber.h"

NSAttributedStringKey const MGActAttributeName = @"MGAct";

@interface MGActReference ()
@property (nonatomic, readwrite, nullable) MGFact *fact;
@property (nonatomic, readwrite, nullable) MGFactImage *image;
@property (nonatomic, readwrite, nullable) MGNote *note;
@end

@implementation MGActReference

+ (instancetype)referenceWithFact:(MGFact *)fact image:(MGFactImage *)image note:(MGNote *)note
{
    MGActReference *r = [[self alloc] init];
    r.fact = fact;
    r.image = image;
    r.note = note;
    return r;
}

- (BOOL)isEqual:(id)object
{
    if (![object isKindOfClass:[MGActReference class]]) return NO;
    MGActReference *o = object;
    return o.fact == self.fact && o.image == self.image && o.note == self.note;
}

- (NSUInteger)hash { return self.fact.hash ^ self.image.hash ^ self.note.hash; }

- (MGFactSource *)primarySource
{
    if (self.image.citation) {
        for (MGFactSource *s in self.fact.sources) {
            if ([s.citation.handle isEqualToString:self.image.citation.handle]) return s;
        }
    }
    if (self.note) {
        for (MGFactSource *s in self.fact.sources) {
            if ([s.citation.noteHandles containsObject:self.note.handle]) return s;
        }
    }
    return self.fact.sources.firstObject;
}

- (NSArray<NSString *> *)headerLinesWithSession:(MGTreeSession *)session
{
    NSMutableArray *lines = [NSMutableArray array];
    if (self.fact) {
        NSString *date = [session.formatter stringFromDate:self.fact.date];
        NSString *title = [MGFactDescriber titleForFact:self.fact relativeGender:MGGenderUnknown];
        NSString *place = [session.formatter displayPlaceOfEvent:self.fact.event];
        NSMutableArray *parts = [NSMutableArray arrayWithObject:title];
        if (date.length) [parts addObject:date];
        if (place.length) [parts addObject:place];
        [lines addObject:[parts componentsJoinedByString:@" · "]];
    }
    MGFactSource *source = [self primarySource];
    if (source) {
        NSMutableArray *parts = [NSMutableArray array];
        if (source.source.title.length) [parts addObject:source.source.title];
        if (source.page.length) [parts addObject:source.page];
        if (parts.count) [lines addObject:[parts componentsJoinedByString:@", "]];
        NSMutableArray *repo = [NSMutableArray array];
        if (source.repository.name.length) [repo addObject:source.repository.name];
        if (source.callNumber.length) [repo addObject:[@"cote " stringByAppendingString:source.callNumber]];
        if (repo.count) [lines addObject:[repo componentsJoinedByString:@", "]];
    } else if (self.image.media.mediaDescription.length) {
        [lines addObject:self.image.media.mediaDescription];
    }
    return lines;
}

@end
