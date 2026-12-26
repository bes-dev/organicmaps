#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * GarminString(NSString * key) NS_SWIFT_NAME(garminString(_:));
FOUNDATION_EXPORT NSNotificationName const MWMGarminStatusChanged;
typedef void (^MWMGarminSelection)(NSString * name, dispatch_block_t confirm);

@protocol MWMGarminService <NSObject>
@property(nonatomic, readonly, nullable) NSString * deviceName;
@property(nonatomic, readonly, nullable) NSString * status;
@property(nonatomic, readonly, nullable) NSString * diagnosticStatus;
@property(nonatomic, readonly) BOOL paired;
@property(nonatomic, readonly) BOOL connected;
@property(nonatomic, readonly) BOOL hasRoute;
@property(nonatomic, readonly) BOOL transferring;

- (void)chooseDevice:(MWMGarminSelection)selection;
- (void)disconnect;
- (void)syncPreferences;
- (void)prepareRoute;
- (void)testPattern:(int)pattern;

@end

@interface MWMGarmin : NSObject
@property(class, nonatomic, readonly, nullable) id<MWMGarminService> shared;
@property(class, nonatomic, readonly) BOOL available;
+ (BOOL)handleURL:(NSURL *)url source:(nullable NSString *)source NS_SWIFT_NAME(handle(_:source:));
+ (void)routeReady;
+ (void)navigationStarted;
+ (void)updateNavigationWithValidTurn:(BOOL)validTurn;
+ (void)updateCarPlayNavigation;
+ (void)stopNavigation;
@end

NS_ASSUME_NONNULL_END
