#import <Foundation/Foundation.h>
#import "BGGeoConfigStore.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^BGScheduleTransitionBlock)(BOOL shouldEnable, NSInteger trackingMode);

@interface BGGeoScheduler : NSObject
- (instancetype)initWithConfig:(BGGeoConfigStore *)config;
- (BOOL)startScheduleWithCallback:(BGScheduleTransitionBlock)callback;
- (void)stopSchedule;
- (void)startHeartbeatWithCallback:(dispatch_block_t)callback;
- (void)stopHeartbeat;
@end

NS_ASSUME_NONNULL_END
