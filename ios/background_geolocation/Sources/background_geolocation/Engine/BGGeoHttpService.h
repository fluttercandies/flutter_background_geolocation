#import <Foundation/Foundation.h>
#import "BGGeoConfigStore.h"
#import "BGGeoDataStore.h"
#import "BGGeoBackgroundTaskManager.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^BGRpcHandlerBlock)(NSArray *commands);

@interface BGGeoHttpService : NSObject
- (instancetype)initWithConfig:(BGGeoConfigStore *)config
                     dataStore:(BGGeoDataStore *)db
             backgroundManager:(BGGeoBackgroundTaskManager *)bgManager;
- (void)setRpcHandler:(BGRpcHandlerBlock)handler;
- (void)startConnectivityMonitoring;
- (void)stopConnectivityMonitoring;
- (void)flushForce:(BOOL)force completion:(void (^ _Nullable)(NSArray<NSDictionary *> * _Nullable locations, NSString * _Nullable error))completion;
- (void)uploadLogToURL:(NSString *)url logText:(NSString *)logText completion:(void (^)(BOOL success))completion;
@end

NS_ASSUME_NONNULL_END
