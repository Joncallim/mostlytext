#import <AppKit/AppKit.h>

// Simulate a system panel that could not connect. No window or system service is created.
@interface MostlyTextUnavailablePanel : NSOpenPanel
@end

static NSUInteger attempts;

@implementation MostlyTextUnavailablePanel
+ (NSUInteger)constructionCount {
    return attempts;
}

- (instancetype)init {
    ++attempts;
    return nil;
}
@end
