#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^BGConfigChangeBlock)(NSSet<NSString *> *dirtyKeys);

@interface BGGeoConfigStore : NSObject

// Geolocation
@property (nonatomic, assign) double desiredAccuracy;
@property (nonatomic, assign) double distanceFilter;
@property (nonatomic, assign) double stationaryRadius;
@property (nonatomic, assign) NSInteger locationTimeout;
@property (nonatomic, assign) BOOL disableElasticity;
@property (nonatomic, assign) double elasticityMultiplier;
@property (nonatomic, assign) BOOL allowIdenticalLocations;
@property (nonatomic, assign) BOOL useSignificantChangesOnly;
@property (nonatomic, copy) NSString *locationAuthorizationRequest;
@property (nonatomic, assign) NSInteger stopTimeout;
@property (nonatomic, assign) NSInteger stopAfterElapsedMinutes;
@property (nonatomic, assign) double geofenceProximityRadius;
@property (nonatomic, assign) BOOL geofenceInitialTriggerEntry;
@property (nonatomic, assign) BOOL geofenceModeHighAccuracy;
@property (nonatomic, assign) BOOL pausesLocationUpdatesAutomatically;
@property (nonatomic, assign) BOOL showsBackgroundLocationIndicator;
@property (nonatomic, assign) NSInteger activityType;

// Filter
@property (nonatomic, assign) NSInteger filterPolicy;
@property (nonatomic, assign) NSInteger filterOdometerPolicy;
@property (nonatomic, assign) BOOL filterUseKalman;
@property (nonatomic, assign) BOOL filterOdometerUseKalman;
@property (nonatomic, assign) NSInteger filterKalmanProfile;
@property (nonatomic, assign) NSInteger filterRollingWindow;
@property (nonatomic, assign) double filterBurstWindow;
@property (nonatomic, assign) double filterMaxBurstDistance;
@property (nonatomic, assign) double filterTrackingAccuracyThreshold;
@property (nonatomic, assign) double filterOdometerAccuracyThreshold;
@property (nonatomic, assign) double filterMaxImpliedSpeed;

// Activity
@property (nonatomic, assign) NSInteger activityRecognitionInterval;
@property (nonatomic, assign) NSInteger minimumActivityRecognitionConfidence;
@property (nonatomic, assign) BOOL disableStopDetection;
@property (nonatomic, assign) NSInteger stopDetectionDelay;
@property (nonatomic, assign) BOOL disableMotionActivityUpdates;
@property (nonatomic, assign) BOOL stopOnStationary;
@property (nonatomic, assign) NSInteger motionTriggerDelay;
@property (nonatomic, copy) NSString *triggerActivities;

// App
@property (nonatomic, assign) BOOL stopOnTerminate;
@property (nonatomic, assign) BOOL startOnBoot;
@property (nonatomic, assign) BOOL enableHeadless;
@property (nonatomic, assign) double heartbeatInterval;
@property (nonatomic, assign) BOOL preventSuspend;
@property (nonatomic, strong) NSMutableArray<NSString *> *schedule;

// Http
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *method;
@property (nonatomic, assign) BOOL autoSync;
@property (nonatomic, assign) NSInteger autoSyncThreshold;
@property (nonatomic, assign) BOOL batchSync;
@property (nonatomic, assign) NSInteger maxBatchSize;
@property (nonatomic, copy) NSString *httpRootProperty;
@property (nonatomic, assign) NSInteger httpTimeout;
@property (nonatomic, assign) BOOL disableAutoSyncOnCellular;
@property (nonatomic, strong) NSMutableDictionary *headers;
@property (nonatomic, strong) NSMutableDictionary *params;

// Authorization
@property (nonatomic, copy) NSString *authStrategy;
@property (nonatomic, copy) NSString *authAccessToken;
@property (nonatomic, copy) NSString *authRefreshToken;
@property (nonatomic, copy) NSString *authRefreshUrl;
@property (nonatomic, assign) NSInteger authExpires;
@property (nonatomic, strong) NSMutableDictionary *authRefreshPayload;
@property (nonatomic, strong) NSMutableDictionary *authRefreshHeaders;

// Persistence
@property (nonatomic, assign) NSInteger persistMode;
@property (nonatomic, assign) NSInteger maxDaysToPersist;
@property (nonatomic, assign) NSInteger maxRecordsToPersist;
@property (nonatomic, copy) NSString *locationsOrderDirection;
@property (nonatomic, copy) NSString *locationTemplate;
@property (nonatomic, copy) NSString *geofenceTemplate;
@property (nonatomic, strong) NSMutableDictionary *extras;

// Logger
@property (nonatomic, assign) BOOL debug;
@property (nonatomic, assign) NSInteger logLevel;
@property (nonatomic, assign) NSInteger logMaxDays;

// Runtime state
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL isMoving;
@property (nonatomic, assign) NSInteger trackingMode;
@property (nonatomic, assign) BOOL schedulerEnabled;
@property (nonatomic, assign) double odometer;
@property (nonatomic, assign) BOOL didLaunchInBackground;
@property (nonatomic, assign) BOOL didDeviceReboot;
@property (nonatomic, assign) BOOL isFirstBoot;

- (void)addListener:(BGConfigChangeBlock)listener;
- (void)resetWithDictionary:(nullable NSDictionary *)dict;
- (NSSet<NSString *> *)applyDictionary:(nullable NSDictionary *)dict notify:(BOOL)notify;
- (NSMutableDictionary *)toStateDictionary;
- (void)commit;


@end

NS_ASSUME_NONNULL_END
