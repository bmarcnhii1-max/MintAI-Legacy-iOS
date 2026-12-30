#import "MAProvider.h"
@interface MASIWCProvider : NSObject <MAProvider>
@property(nonatomic,copy)NSString *apiKey,*baseURLString,*model;
- (void)listModels:(void(^)(NSArray *models,NSError *error))done;
@end
