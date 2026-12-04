#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Objective-C exceptions can't be caught in Swift; some Apple APIs (AVAssetExportSession among them)
/// raise one instead of returning an error, which would otherwise end the app.
@interface FCExceptionCatcher : NSObject
/// Runs `block`. Returns nil when it finished, or "Name: reason" when it raised an exception.
+ (nullable NSString *)run:(NS_NOESCAPE void (^)(void))block;
@end

NS_ASSUME_NONNULL_END
