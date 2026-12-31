// MintAI OAuth fork additions, GPL-3.0. Native, public OAuth client.
#import <Foundation/Foundation.h>
@class UIViewController;
typedef void (^MAVoidResult)(NSError *error);
typedef void (^MATokenResult)(NSString *token, NSError *error);
@interface MASIWC : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSString *selected;
- (NSArray *)accounts; // sanitized rows: client_id, email only
- (BOOL)canUsePlan;
- (void)signIn:(NSString *)client completion:(MAVoidResult)done;
// iOS 9+ only. The optional system Safari panel cannot expose page contents to MintAI.
+ (BOOL)hasSystemSafariPanel;
- (void)signIn:(NSString *)client inSystemSafariFrom:(UIViewController *)presenter completion:(MAVoidResult)done;
// A synthetic, one-time loopback URL only; never opens an OAuth page.
- (void)testYozoraManually:(BOOL)manual completion:(MAVoidResult)done;
- (void)cancelSignIn;
- (void)signOut:(MAVoidResult)done;
- (void)withToken:(MATokenResult)done;
@end
NSError *MASIWCError(NSString *message);
