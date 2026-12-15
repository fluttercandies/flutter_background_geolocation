#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "BGGeoConfigStore.h"

NS_ASSUME_NONNULL_BEGIN

/**
 * Manages iOS UIBackgroundTask keep-alive timers and background suspension prevention:
 * - UIBackgroundTaskIdentifier registry for user & internal tasks
 * - Private CLLocationManager for preventSuspend keep-alive & location-pulse background time renewal
 *   (watches UIApplication.sharedApplication.backgroundTimeRemaining <= 180s)
 */
@interface BGGeoBackgroundTaskManager : NSObject
- (instancetype)initWithConfig:(BGGeoConfigStore *)config;
- (UIBackgroundTaskIdentifier)createBackgroundTask;
- (void)stopBackgroundTask:(UIBackgroundTaskIdentifier)taskId;
- (UIBackgroundTaskIdentifier)startPreventSuspend;
- (void)stopPreventSuspend:(UIBackgroundTaskIdentifier)taskId;
- (void)stopAllPreventSuspend;
@end

NS_ASSUME_NONNULL_END
