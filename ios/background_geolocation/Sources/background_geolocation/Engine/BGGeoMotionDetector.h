#import <Foundation/Foundation.h>
#import "BGGeoConfigStore.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^BGMotionStateBlock)(BOOL isMoving);

@interface BGGeoMotionDetector : NSObject
@property (nonatomic, copy, readonly) NSString *currentActivityType;
@property (nonatomic, assign, readonly) NSInteger currentActivityConfidence;

- (instancetype)initWithConfig:(BGGeoConfigStore *)config;
- (NSDictionary *)currentActivityDictionary;
- (void)startWithCallback:(BGMotionStateBlock)callback;
- (void)stop;
- (void)cancelTimers;
- (void)scheduleStopTimeout:(dispatch_block_t)onStopConfirmed;
- (void)resetStopTimeout;
- (BOOL)isTriggerActivityAllowed:(NSString *)activityType;
@end

NS_ASSUME_NONNULL_END
