#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const BGEventLocation;
extern NSString *const BGEventMotionChange;
extern NSString *const BGEventLocationFilter;
extern NSString *const BGEventActivityChange;
extern NSString *const BGEventProviderChange;
extern NSString *const BGEventGeofencesChange;
extern NSString *const BGEventGeofence;
extern NSString *const BGEventHeartbeat;
extern NSString *const BGEventHttp;
extern NSString *const BGEventSchedule;
extern NSString *const BGEventPowerSaveChange;
extern NSString *const BGEventConnectivityChange;
extern NSString *const BGEventEnabledChange;
extern NSString *const BGEventNotificationAction;
extern NSString *const BGEventAuthorization;
extern NSString *const BGEventWatchPosition;

typedef void (^BGEventHandler)(id payload);

@interface BGGeoEventBus : NSObject
+ (instancetype)sharedInstance;
- (NSString *)on:(NSString *)event handler:(BGEventHandler)handler;
- (void)off:(NSString *)event token:(NSString *)token;
- (void)emit:(NSString *)event payload:(id)payload;
@end

NS_ASSUME_NONNULL_END
