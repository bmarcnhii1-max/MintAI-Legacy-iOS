#import <Foundation/Foundation.h>
#import <Security/Security.h>
NSString *MAURL64(NSData *data);
NSDictionary *MAQueryPairs(NSString *query);
NSString *MAFormEncode(NSDictionary *fields);
NSDictionary *MACheckIDToken(NSString *jwt,NSDictionary *jwks,NSString *client,NSString *nonce);
NSDictionary *MAReadOAuthStore(OSStatus *status);
BOOL MAWriteOAuthStore(NSDictionary *db);
